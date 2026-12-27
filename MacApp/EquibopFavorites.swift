import Foundation

// Chromium keeps the latest setting in either a LevelDB table or its write log.
// Read immutable snapshots of individual files without opening or locking the database.
enum EquibopFavorites {
    private static let key = Array("_https://discord.com\0\u{1}UserSettingsProtoStore-Cache".utf8)
    private static let invalid = DiscordDesktopError.cacheUnavailable
    private typealias Bytes = ArraySlice<UInt8>

    static func read() throws -> [DiscordExport.Favorite] {
        let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                  appropriateFor: nil, create: false)
        let directory = support.appendingPathComponent("equibop/sessionData/Local Storage/leveldb")
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        var newest: (sequence: Int, value: Bytes)?
        func accept(_ sequence: Int, _ value: Bytes) {
            if sequence > (newest?.sequence ?? -1) { newest = (sequence, value) }
        }
        for file in files where ["ldb", "log"].contains(file.pathExtension) {
            guard let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                  size <= 32 * 1024 * 1024 else { throw invalid }
            let bytes = Array(try Data(contentsOf: file))[...]
            if file.pathExtension == "log" {
                try scanLog(bytes, accept)
            } else {
                try scanTable(bytes, accept)
            }
        }
        guard let value = newest?.value, value.first == 1,
              let root = try JSONSerialization.jsonObject(with: Data(value.dropFirst())) as? [String: Any],
              let state = root["_state"] as? [String: Any],
              let frecency = state["2"] as? [String: Any],
              let encoded = frecency["proto"] as? String,
              let data = Data(base64Encoded: encoded) else { throw invalid }
        return try decode(Array(data)[...])
    }

    private struct Cursor {
        var rest: Bytes
        init(_ bytes: Bytes) { rest = bytes }

        mutating func take(_ n: Int) throws -> Bytes {
            guard n >= 0, n <= rest.count else { throw invalid }
            defer { rest = rest.dropFirst(n) }
            return rest.prefix(n)
        }

        mutating func little(_ n: Int) throws -> Int {
            try take(n).reversed().reduce(0) { ($0 << 8) | Int($1) }
        }

        mutating func number() throws -> Int {
            var value = 0
            for shift in stride(from: 0, through: 56, by: 7) {
                guard let byte = rest.popFirst() else { throw invalid }
                value |= Int(byte & 127) << shift
                if byte < 128 { return value }
            }
            throw invalid
        }

        mutating func blob() throws -> Bytes { try take(number()) }
    }

    // LevelDB log records are split across 32 KiB physical blocks. Ignore an incomplete final write.
    private static func scanLog(_ bytes: Bytes, _ accept: (Int, Bytes) -> Void) throws {
        var file = Cursor(bytes)
        var record = [UInt8]()
        while !file.rest.isEmpty {
            var block = Cursor(try file.take(min(32768, file.rest.count)))
            while block.rest.count >= 7 {
                _ = try block.take(4)
                let length = try block.little(2)
                let type = try block.little(1)
                if type == 0 { break }
                guard (1...4).contains(type) else { throw invalid }
                if length > block.rest.count { break }
                if type == 1 || type == 2 { record.removeAll(keepingCapacity: true) }
                record += try block.take(length)
                guard type == 1 || type == 4 else { continue }
                var batch = Cursor(record[...])
                let start = try batch.little(8)
                let count = try batch.little(4)
                guard start >= 0, start <= Int.max - count else { throw invalid }
                for index in 0..<count {
                    let kind = try batch.little(1)
                    guard kind <= 1 else { throw invalid }
                    let name = try batch.blob()
                    let value: Bytes = kind == 1 ? try batch.blob() : []
                    if name.elementsEqual(key) { accept(start + index, value) }
                }
                record.removeAll(keepingCapacity: true)
            }
        }
    }

    private static func scanTable(_ bytes: Bytes, _ accept: (Int, Bytes) -> Void) throws {
        guard bytes.count >= 48 else { throw invalid }
        var footer = Cursor(bytes.suffix(48))
        _ = try footer.number() // metaindex handle
        _ = try footer.number()
        func block(_ handle: Cursor) throws -> Bytes {
            var cursor = handle
            let offset = try cursor.number()
            let size = try cursor.number()
            var source = Cursor(bytes.dropFirst(offset))
            let data = try source.take(size)
            switch try source.little(1) {
            case 0: return data
            case 1: return try decompress(data)
            default: throw invalid
            }
        }
        try entries(block(footer)) { _, handle in
            try entries(block(Cursor(handle))) { name, value in
                guard name.count == key.count + 8, name.starts(with: key) else { return }
                var trailer = Cursor(name.suffix(8))
                let kind = try trailer.little(1)
                accept(try trailer.little(7), kind == 1 ? value : [])
            }
        }
    }

    private static func entries(_ block: Bytes, visit: ([UInt8], Bytes) throws -> Void) throws {
        var tail = Cursor(block.suffix(4))
        let restartBytes = 4 * (1 + (try tail.little(4)))
        guard restartBytes <= block.count else { throw invalid }
        var cursor = Cursor(block.dropLast(restartBytes))
        var name = [UInt8]()
        while !cursor.rest.isEmpty {
            let shared = try cursor.number()
            let suffix = try cursor.number()
            let length = try cursor.number()
            guard shared <= name.count else { throw invalid }
            name.removeLast(name.count - shared)
            name += try cursor.take(suffix)
            try visit(name, cursor.take(length))
        }
    }

    // Raw Snappy block, with overlapping back-references.
    private static func decompress(_ data: Bytes) throws -> Bytes {
        var cursor = Cursor(data)
        let size = try cursor.number()
        guard size <= 16 * 1024 * 1024 else { throw invalid }
        var output = [UInt8]()
        output.reserveCapacity(size)
        while !cursor.rest.isEmpty {
            let tag = try cursor.little(1)
            let kind = tag & 3
            let code = tag >> 2
            if kind == 0 {
                let length = 1 + (code < 60 ? code : try cursor.little(code - 59))
                guard length <= size - output.count else { throw invalid }
                output += try cursor.take(length)
            } else {
                let length = kind == 1 ? 4 + (code & 7) : code + 1
                var distance = try cursor.little(1 << (kind - 1))
                if kind == 1 { distance += (tag & 224) << 3 }
                guard distance > 0, distance <= output.count, length <= size - output.count else { throw invalid }
                for _ in 0..<length { output.append(output[output.count - distance]) }
            }
        }
        guard output.count == size else { throw invalid }
        return output[...]
    }

    private static func fields(_ data: Bytes, visit: (Int, Bytes?, Int?) throws -> Void) throws {
        var cursor = Cursor(data)
        while !cursor.rest.isEmpty {
            let tag = try cursor.number()
            switch tag & 7 {
            case 0: try visit(tag >> 3, nil, cursor.number())
            case 1: _ = try cursor.take(8)
            case 2: try visit(tag >> 3, cursor.blob(), nil)
            case 5: _ = try cursor.take(4)
            default: throw invalid
            }
        }
    }

    // FrecencyUserSettings.favorite_gifs (2) → gifs (1), a URL-keyed protobuf map.
    private static func decode(_ data: Bytes) throws -> [DiscordExport.Favorite] {
        var result = [DiscordExport.Favorite]()
        try fields(data) { field, favorites, _ in
            guard field == 2, let favorites else { return }
            try fields(favorites) { field, entry, _ in
                guard field == 1, let entry else { return }
                var url: String?, src: String?, order: Int?, format: Int?
                try fields(entry) { field, bytes, _ in
                    guard let bytes else { return }
                    if field == 1 { url = String(bytes: bytes, encoding: .utf8) }
                    if field == 2 {
                        try fields(bytes) { field, value, number in
                            if field == 1 { format = number }
                            if field == 2, let value { src = String(bytes: value, encoding: .utf8) }
                            if field == 5 { order = number }
                        }
                    }
                }
                // Protobuf omits zero values, so a missing format is also a non-GIF favorite.
                guard let format, format != 0, let url, URL(string: url)?.scheme == "https" else { return }
                guard result.count < GIFLibrary.maxEntries else { throw invalid }
                result.append(.init(url: url, src: src, order: order))
            }
        }
        guard !result.isEmpty else { throw invalid }
        return result.sorted { ($0.order ?? 0) > ($1.order ?? 0) }
    }
}
