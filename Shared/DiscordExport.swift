import Foundation

struct DiscordExport: Codable {
    let format: String
    let favorites: [Favorite]

    struct Favorite: Codable {
        let url: String
        let src: String?
        let order: Int?

        var mediaURLs: [URL] {
            var urls = [URL]()
            for address in [src, url].compactMap({ $0 }) {
                guard let link = URL(string: address.hasPrefix("//") ? "https:" + address : address),
                      link.scheme == "https", link.host != nil, link.user == nil, link.password == nil,
                      !urls.contains(link) else { continue }
                urls.append(link)
            }
            return urls
        }

        var expiredAttachment: Bool {
            guard let src, let link = URL(string: src),
                  ["media.discordapp.net", "cdn.discordapp.com"].contains(link.host),
                  link.path.hasPrefix("/attachments/"),
                  let hex = URLComponents(url: link, resolvingAgainstBaseURL: false)?
                    .queryItems?.first(where: { $0.name == "ex" })?.value,
                  let seconds = UInt64(hex, radix: 16) else { return false }
            return TimeInterval(seconds) <= Date.now.timeIntervalSince1970
        }

        static func originalMedia(_ link: URL) -> URL? {
            if link.host == "media.discordapp.net", link.path.hasPrefix("/attachments/"),
               var parts = URLComponents(url: link, resolvingAgainstBaseURL: false) {
                // Discord's preview can be WebP or fail even when the signed original works.
                let signature = (parts.queryItems ?? []).filter { ["ex", "is", "hm"].contains($0.name) }
                guard Set(signature.map(\.name)).count == 3 else { return nil }
                parts.host = "cdn.discordapp.com"
                parts.queryItems = signature
                return parts.url
            }
            if link.host == "media.tenor.com", link.pathExtension == "webm",
               link.pathComponents.count == 3, link.pathComponents[1].hasSuffix("AAAPs") {
                // Tenor encodes the MP4 rendition in the ID.
                let id = link.pathComponents[1].dropLast() + "o"
                return link.deletingLastPathComponent().deletingLastPathComponent()
                    .appendingPathComponent(String(id)).appendingPathComponent("tenor.mp4")
            }
            return nil
        }
    }

    // Renew signed sources without adding favorites from a different list or changing order.
    static func renewing(_ saved: [Favorite], from current: [Favorite]) -> [Favorite] {
        let fresh = Dictionary(current.map { ($0.url, $0) }, uniquingKeysWith: { first, _ in first })
        return saved.map { favorite in
            guard favorite.expiredAttachment, let replacement = fresh[favorite.url],
                  !replacement.expiredAttachment, let src = replacement.src,
                  let source = URL(string: src), source.scheme == "https",
                  source.path == URL(string: favorite.src ?? "")?.path,
                  ["media.discordapp.net", "cdn.discordapp.com"].contains(source.host),
                  let query = URLComponents(url: source, resolvingAgainstBaseURL: false)?.queryItems,
                  Set(query.map(\.name)).isSuperset(of: ["ex", "is", "hm"]) else { return favorite }
            return Favorite(url: favorite.url, src: src, order: favorite.order)
        }
    }

    static func read(_ file: URL) throws -> [Favorite] {
        let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= GIFLibrary.maxHeader else { throw ImportError.invalidExport }
        let result = try JSONDecoder().decode(Self.self, from: Data(contentsOf: file))
        guard result.format == "gifrelay-discord-v1", !result.favorites.isEmpty,
              result.favorites.count <= GIFLibrary.maxEntries else { throw ImportError.invalidExport }
        return try normalized(result.favorites)
    }

    static func normalized(_ favorites: [Favorite]) throws -> [Favorite] {
        var seen = Set<String>()
        let sorted = favorites.sorted { ($0.order ?? 0) > ($1.order ?? 0) }
        let unique = sorted.filter { validURL($0.url) && seen.insert($0.url).inserted }
        guard !unique.isEmpty, unique.count <= GIFLibrary.maxEntries else { throw ImportError.invalidExport }
        return unique
    }

    private static func validURL(_ address: String) -> Bool {
        guard let url = URL(string: address) else { return false }
        return url.scheme == "https" && url.host != nil && url.user == nil && url.password == nil
    }

    static func write(_ favorites: [Favorite], to file: URL) throws {
        let export = Self(format: "gifrelay-discord-v1", favorites: try normalized(favorites))
        let data = try JSONEncoder().encode(export)
        guard data.count <= GIFLibrary.maxHeader else { throw ImportError.invalidExport }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: file, options: .atomic)
    }

    static func title(_ favorite: DiscordExport.Favorite) -> String {
        guard let url = URL(string: favorite.url) else { return "Favorite GIF" }
        let name = url.deletingPathExtension().lastPathComponent
            .replacingOccurrences(of: "-", with: " ")
            .replacingOccurrences(of: "_", with: " ")
        return name.isEmpty ? "Favorite GIF" : name
    }
}

enum ImportError: LocalizedError {
    case invalidExport, unavailable, videoTooLong, libraryFull

    var errorDescription: String? {
        switch self {
        case .invalidExport: "Invalid favorites list. Refresh on your computer and try again."
        case .unavailable: "The GIF provider did not return usable media."
        case .videoTooLong: "The GIF video exceeds the 30-second conversion limit."
        case .libraryFull: "This GIF would exceed the local library size limit."
        }
    }
}

extension GIFLibrary {
    var favoritesURL: URL { root.appendingPathComponent("favorites.json") }
}
