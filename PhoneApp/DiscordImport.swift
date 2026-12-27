import AVFoundation
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum DiscordImport {
    static let maxSourceBytes = 64 * 1024 * 1024

    static func download(_ favorite: DiscordExport.Favorite) async throws -> Data {
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        let urls = favorite.mediaURLs.flatMap { link in
            [DiscordExport.Favorite.originalMedia(link), link].compactMap { $0 }
        }
        var seen = Set<URL>()
        var lastError: Error = ImportError.unavailable
        var networkFailed = false
        for url in urls where seen.insert(url).inserted {
            do {
                var request = URLRequest(url: url, timeoutInterval: 20)
                request.setValue("image/gif, video/mp4, image/webp, */*", forHTTPHeaderField: "Accept")
                let (file, response) = try await session.download(for: request)
                defer { try? FileManager.default.removeItem(at: file) }
                guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                      http.url?.scheme == "https",
                      let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                      size > 0, size <= maxSourceBytes else { continue }
                let bytes = try Data(contentsOf: file, options: .mappedIfSafe)
                return try await convert(bytes, file: file, mime: http.mimeType ?? "", extension: url.pathExtension)
            } catch {
                try Task.checkCancellation()
                if let network = error as? URLError {
                    if network.interruptsSync { throw network }
                    networkFailed = true
                }
                lastError = error
            }
        }
        // A dead host and a dropped connection can fail alike. Only the latter should pause the sync.
        if networkFailed, await !online(session) {
            try Task.checkCancellation()
            throw URLError(.networkConnectionLost)
        }
        throw lastError
    }

    private static func online(_ session: URLSession) async -> Bool {
        let request = URLRequest(url: URL(string: "https://www.apple.com/library/test/success.html")!, timeoutInterval: 10)
        guard let (data, response) = try? await session.data(for: request) else { return false }
        return (response as? HTTPURLResponse)?.statusCode == 200 && String(decoding: data, as: UTF8.self).contains("Success")
    }

    static func convert(_ bytes: Data, file: URL, mime: String, extension ext: String) async throws -> Data {
        if GIFLibrary.isGIF(bytes) {
            return bytes
        }
        if let image = try? await convertImage(bytes) { return image }
        try Task.checkCancellation()
        guard mime.hasPrefix("video/") || ["mp4", "mov", "m4v"].contains(ext.lowercased())
                || bytes.dropFirst(4).starts(with: "ftyp".utf8) else { throw ImportError.unavailable }
        return try await convertVideo(file, pathExtension: ext.lowercased())
    }

    static func animated(_ data: Data) -> Bool {
        guard GIFLibrary.isGIF(data), let source = CGImageSourceCreateWithData(data as CFData, nil) else { return false }
        return CGImageSourceGetCount(source) > 1
    }

    private static func convertImage(_ bytes: Data) async throws -> Data {
        guard let source = CGImageSourceCreateWithData(bytes as CFData, nil) else { throw LibraryError.invalidGIF }
        let count = CGImageSourceGetCount(source)
        guard (1...600).contains(count) else { throw LibraryError.invalidGIF }
        return try await encode(count: count) { index in
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: count > 180 || bytes.count > GIFLibrary.maxGIF ? 240 : 480,
                kCGImageSourceCreateThumbnailWithTransform: true
            ]
            guard let image = CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary) else {
                throw LibraryError.invalidGIF
            }
            let props = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [String: Any]
            let animation = props?["{GIF}"] as? [String: Any] ?? props?["{WebP}"] as? [String: Any] ?? props?["{PNG}"] as? [String: Any]
            let delay = animation?["UnclampedDelayTime"] as? Double ?? animation?["DelayTime"] as? Double ?? 0.1
            return (image, max(0.02, delay))
        }
    }

    private static func convertVideo(_ file: URL, pathExtension: String) async throws -> Data {
        let ext = ["mov", "m4v", "mp4"].contains(pathExtension) ? pathExtension : "mp4"
        let video = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            .appendingPathExtension(ext)
        try FileManager.default.moveItem(at: file, to: video)
        defer { try? FileManager.default.removeItem(at: video) }
        let asset = AVURLAsset(url: video)
        let seconds = try await asset.load(.duration).seconds
        guard seconds.isFinite, seconds > 0 else { throw LibraryError.invalidGIF }
        guard seconds <= 30 else { throw ImportError.videoTooLong }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 360, height: 360)
        generator.requestedTimeToleranceBefore = CMTime(value: 1, timescale: 12)
        generator.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 12)
        let count = max(2, Int(ceil(seconds * 12)))
        let frameDelay = seconds / Double(count)
        return try await encode(count: count) { index in
            let time = CMTime(seconds: Double(index) * frameDelay, preferredTimescale: 600)
            let image = try await generator.image(at: time).image
            return (image, max(0.02, frameDelay))
        }
    }

    private static func encode(count: Int, frame: (Int) async throws -> (CGImage, Double)) async throws -> Data {
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.gif.identifier as CFString, count, nil) else {
            throw LibraryError.invalidGIF
        }
        CGImageDestinationSetProperties(destination, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        for index in 0..<count {
            try Task.checkCancellation()
            let (image, delay) = try await frame(index)
            let properties = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: delay]]
            CGImageDestinationAddImage(destination, image, properties as CFDictionary)
            guard output.length <= GIFLibrary.maxGIF else { throw LibraryError.invalidGIF }
        }
        guard CGImageDestinationFinalize(destination), output.length <= GIFLibrary.maxGIF else {
            throw LibraryError.invalidGIF
        }
        return output as Data
    }
}

private extension URLError {
    var interruptsSync: Bool {
        [.notConnectedToInternet, .networkConnectionLost, .dataNotAllowed].contains(code)
    }
}

struct SyncCheckpoint: Codable {
    var next = 0
    var failed = 0
    var expired: Int? // Older checkpoints omit this count.
}

extension GIFLibrary {
    var checkpointURL: URL { root.appendingPathComponent("pending-sync.json") }

    func saveCheckpoint(_ checkpoint: SyncCheckpoint) throws {
        try JSONEncoder().encode(checkpoint).write(to: checkpointURL, options: .atomic)
    }

    func syncFavorites(_ favorites: [DiscordExport.Favorite],
                       resume: SyncCheckpoint = SyncCheckpoint(),
                       checkpoint: (SyncCheckpoint) throws -> Void = { _ in },
                       fetch: (DiscordExport.Favorite) async throws -> Data = DiscordImport.download,
                       progress: (Int) async -> Void) async throws -> (failed: Int, expired: Int) {
        var manifest = try read()
        var index = manifest.discordIndex ?? [:]
        var items = manifest.items
        var total = items.reduce(0) { $0 + $1.bytes }
        var failed = resume.failed
        var expired = resume.expired ?? 0
        // Keep favorites newest first, followed by files added another way.
        func save() throws {
            let saved = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
            var seen = Set<String>()
            let ordered = favorites.compactMap { index[$0.url] }.filter { seen.insert($0).inserted }.compactMap { saved[$0] }
            items = ordered + items.filter { !seen.contains($0.id) }
            guard items != manifest.items || index != manifest.discordIndex else { return }
            manifest = GIFManifest(items: items, updated: .now, discordIndex: index, manualIDs: manifest.manualIDs)
            try commit(manifest)
        }
        for (offset, favorite) in favorites.enumerated().dropFirst(resume.next) {
            try Task.checkCancellation()
            if offset > resume.next {
                try checkpoint(SyncCheckpoint(next: offset, failed: failed, expired: expired))
            }
            await progress(offset + 1)
            if let id = index[favorite.url], let entry = items.first(where: { $0.id == id }),
               let bytes = try? Data(contentsOf: url(for: entry), options: .mappedIfSafe),
               (try? Self.entry(for: bytes, title: entry.title))?.id == id {
                continue
            }
            let data: Data
            let entry: GIFEntry
            do {
                data = try await fetch(favorite)
                entry = try Self.entry(for: data, title: DiscordExport.title(favorite))
            } catch {
                try Task.checkCancellation()
                if let network = error as? URLError, network.interruptsSync { throw network }
                if favorite.expiredAttachment { expired += 1 }
                failed += 1
                continue
            }
            let isNew = !items.contains { $0.id == entry.id }
            if isNew {
                guard items.count < Self.maxEntries, total + entry.bytes <= Self.maxLibrary else {
                    throw ImportError.libraryFull
                }
                total += entry.bytes
                items.append(entry)
            }
            // Commit each success so a suspended or interrupted sync can resume.
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            try data.write(to: url(for: entry), options: .atomic)
            index[favorite.url] = entry.id
            try save()
        }
        try save()
        return (failed, expired)
    }
}
