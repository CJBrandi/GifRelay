import Foundation

struct DiscordExport: Codable {
    let format: String
    let favorites: [Favorite]

    struct Favorite: Codable {
        let url: String
        let src: String?
        let order: Int?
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
        let unique = sorted.filter { seen.insert($0.url).inserted }
        guard !unique.isEmpty, unique.count <= GIFLibrary.maxEntries,
              unique.allSatisfy({ validURL($0.url) }) else { throw ImportError.invalidExport }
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
        case .invalidExport: "Invalid favorites list. Refresh on the Mac and try again."
        case .unavailable: "The GIF provider did not return usable media."
        case .videoTooLong: "The GIF video exceeds the 30-second conversion limit."
        case .libraryFull: "This GIF would exceed the local library size limit."
        }
    }
}

extension GIFLibrary {
    var favoritesURL: URL { root.appendingPathComponent("favorites.json") }
}
