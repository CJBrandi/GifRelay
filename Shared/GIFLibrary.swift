import CryptoKit
import Foundation
import ImageIO

struct GIFEntry: Codable, Identifiable, Equatable {
    let id: String
    let title: String
    let bytes: Int

    var filename: String { id + ".gif" }
}

struct GIFManifest: Codable {
    let items: [GIFEntry]
    let updated: Date
    var discordIndex: [String: String]? = nil
    var manualIDs: Set<String>? = nil
}

struct GIFLibrary: Sendable {
    let root: URL
    static let maxGIF = 20 * 1024 * 1024
    static let maxLibrary = 768 * 1024 * 1024
    static let maxEntries = 2_000
    static let maxHeader = 2 * 1024 * 1024
    private static let maxTitleBytes = 512
    private static let signature = Data("GIFRELAY1\n".utf8)

    var manifestURL: URL { root.appendingPathComponent("library.json") }

    static func local() throws -> Self {
        #if os(macOS)
        let support = try FileManager.default.url(for: .applicationSupportDirectory,
                                                  in: .userDomainMask, appropriateFor: nil, create: true)
        return Self(root: support.appendingPathComponent("GifRelay", isDirectory: true))
        #else
        guard let group = Bundle.main.object(forInfoDictionaryKey: "GifRelayAppGroup") as? String,
              let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else {
            throw LibraryError.storage
        }
        return Self(root: container.appendingPathComponent("Library/GifRelay", isDirectory: true))
        #endif
    }

    func read() throws -> GIFManifest {
        guard FileManager.default.fileExists(atPath: manifestURL.path) else {
            return GIFManifest(items: [], updated: .distantPast)
        }
        let manifest = try JSONDecoder().decode(GIFManifest.self, from: Data(contentsOf: manifestURL))
        try Self.validate(manifest)
        return manifest
    }

    func url(for entry: GIFEntry) -> URL { root.appendingPathComponent(entry.filename) }

    func commit(_ manifest: GIFManifest) throws {
        try Self.validate(manifest)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try JSONEncoder().encode(manifest).write(to: manifestURL, options: .atomic)
    }

    static func isGIF(_ data: Data) -> Bool {
        guard data.count >= 6, data.count <= maxGIF,
              data.starts(with: Data("GIF87a".utf8)) || data.starts(with: Data("GIF89a".utf8)),
              let image = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetCount(image) > 0,
              CGImageSourceGetStatus(image) == .statusComplete else { return false }
        return true
    }

    private static func validate(_ manifest: GIFManifest) throws {
        guard manifest.items.count <= maxEntries else { throw LibraryError.invalidArchive }
        var total = 0
        var ids = Set<String>()
        for entry in manifest.items {
            guard entry.id.utf8.count == 64,
                  entry.id.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }),
                  ids.insert(entry.id).inserted,
                  (6...maxGIF).contains(entry.bytes),
                  !entry.title.isEmpty, entry.title.utf8.count <= maxTitleBytes else { throw LibraryError.invalidArchive }
            total += entry.bytes
            guard total <= maxLibrary else { throw LibraryError.invalidArchive }
        }
    }

    func export(to destination: URL) throws {
        let manifest = try read()
        let portable = GIFManifest(items: manifest.items, updated: manifest.updated)
        let header = try JSONEncoder().encode(portable)
        let staging = destination.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
        guard FileManager.default.createFile(atPath: staging.path, contents: nil) else { throw LibraryError.storage }
        defer { try? FileManager.default.removeItem(at: staging) }
        let output = try FileHandle(forWritingTo: staging)
        defer { try? output.close() }
        try output.write(contentsOf: Self.signature)
        var length = UInt32(header.count).bigEndian
        try output.write(contentsOf: Data(bytes: &length, count: 4))
        try output.write(contentsOf: header)
        for entry in manifest.items {
            let data = try Data(contentsOf: url(for: entry), options: .mappedIfSafe)
            guard data.count == entry.bytes, Self.isGIF(data) else { throw LibraryError.invalidArchive }
            try output.write(contentsOf: data)
        }
        try output.synchronize()
        if FileManager.default.fileExists(atPath: destination.path) {
            _ = try FileManager.default.replaceItemAt(destination, withItemAt: staging)
        } else {
            try FileManager.default.moveItem(at: staging, to: destination)
        }
    }

    func install(from source: URL) throws -> GIFManifest {
        let input = try FileHandle(forReadingFrom: source)
        defer { try? input.close() }
        func readExactly(_ count: Int) throws -> Data {
            var data = Data()
            while data.count < count {
                guard let chunk = try input.read(upToCount: count - data.count), !chunk.isEmpty else {
                    throw LibraryError.invalidArchive
                }
                data.append(chunk)
            }
            return data
        }
        guard try readExactly(Self.signature.count) == Self.signature else { throw LibraryError.invalidArchive }
        let headerLength = try readExactly(4).reduce(0) { ($0 << 8) | Int($1) }
        guard (1...Self.maxHeader).contains(headerLength) else { throw LibraryError.invalidArchive }
        let manifest = try JSONDecoder().decode(GIFManifest.self, from: readExactly(headerLength))
        try Self.validate(manifest)
        let previous = try read()
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        #if os(iOS)
        var directory = root
        var settings = URLResourceValues()
        settings.isExcludedFromBackup = true
        try directory.setResourceValues(settings)
        #endif
        let existing = Set(previous.items.map(\.id))
        let additions = manifest.items.filter { !existing.contains($0.id) }
        let merged = GIFManifest(items: previous.items + additions, updated: .now,
                                 discordIndex: previous.discordIndex,
                                 manualIDs: (previous.manualIDs ?? existing).union(manifest.items.map(\.id)))
        try Self.validate(merged)
        var installed: [URL] = []
        do {
            for entry in manifest.items {
                let data = try readExactly(entry.bytes)
                guard let normalized = try? Self.entry(for: data, title: entry.title),
                      normalized.id == entry.id else { throw LibraryError.invalidArchive }
                let destination = url(for: entry)
                if !FileManager.default.fileExists(atPath: destination.path) {
                    try data.write(to: destination, options: .atomic)
                    installed.append(destination)
                }
            }
            guard try input.read(upToCount: 1)?.isEmpty != false else { throw LibraryError.invalidArchive }
            try commit(merged)
        } catch {
            for url in installed { try? FileManager.default.removeItem(at: url) }
            throw error
        }
        return merged
    }

    static func entry(for data: Data, title: String) throws -> GIFEntry {
        guard isGIF(data) else { throw LibraryError.invalidGIF }
        let id = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        var safeTitle = String(title.prefix(120))
        while safeTitle.utf8.count > maxTitleBytes { safeTitle.removeLast() }
        return GIFEntry(id: id, title: safeTitle.isEmpty ? "Favorite GIF" : safeTitle, bytes: data.count)
    }
}

enum LibraryError: LocalizedError {
    case storage, invalidArchive, invalidGIF

    var errorDescription: String? {
        switch self {
        case .storage: "GifRelay could not open its local library. Check the app’s storage and signing settings."
        case .invalidArchive: "This GifRelay library is incomplete or invalid."
        case .invalidGIF: "The downloaded file is not a supported GIF."
        }
    }
}
