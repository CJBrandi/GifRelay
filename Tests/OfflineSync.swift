import Foundation

@main
struct OfflineSync {
    @MainActor
    static func transfer(_ source: URL, to destination: URL) throws {
        let json = try Data(contentsOf: source)
        let packet = SyncFrame.encode(json)
        precondition(SyncFrame.length(packet.prefix(4), limit: GIFLibrary.maxHeader) == json.count)
        precondition(SyncFrame.length(packet.prefix(3), limit: GIFLibrary.maxHeader) == nil)
        precondition(SyncFrame.length(packet.prefix(4), limit: json.count - 1) == nil)
        precondition(SyncFrame.length(Data(repeating: 0, count: 4), limit: 128) == nil)
        try packet.dropFirst(4).write(to: destination)
        let received = try Data(contentsOf: destination)
        precondition(received == json)
    }

    @MainActor
    static func main() async throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1])
        let mac = GIFLibrary(root: root.appendingPathComponent("mac"))
        let phone = GIFLibrary(root: root.appendingPathComponent("phone"))
        let first = DiscordExport.Favorite(url: "https://example.invalid/a", src: "//example.invalid/a.gif", order: 2)
        let second = DiscordExport.Favorite(url: "https://example.invalid/b", src: nil, order: 1)
        try DiscordExport.write([second, first, first], to: mac.favoritesURL)
        let received = root.appendingPathComponent("received.json")
        try transfer(mac.favoritesURL, to: received)
        let links = try DiscordExport.read(received)
        precondition(links.map(\.url) == [first.url, second.url])
        let insecure = DiscordExport.Favorite(url: "http://example.invalid/c", src: nil, order: 3)
        let secureOnly = try DiscordExport.normalized([insecure, first, second])
        precondition(secureOnly.map(\.url) == [first.url, second.url])
        let gif = try Data(contentsOf: root.appendingPathComponent("sample.gif"))
        let longTitle = try GIFLibrary.entry(for: gif, title: String(repeating: "कि", count: 120)).title
        precondition(!longTitle.isEmpty && longTitle.utf8.count <= 512)
        let video = root.appendingPathComponent("sample.mp4")
        let converted = try await DiscordImport.convert(Data(contentsOf: video), file: video,
                                                        mime: "video/mp4", extension: "mp4")
        precondition(DiscordImport.animated(converted))
        let signed = URL(string: "https://media.discordapp.net/attachments/1/2/a.gif?format=webp&ex=1&is=2&hm=3")!
        precondition(DiscordExport.Favorite.originalMedia(signed)?.absoluteString ==
                     "https://cdn.discordapp.com/attachments/1/2/a.gif?ex=1&is=2&hm=3")
        let tenor = URL(string: "https://media.tenor.com/fooAAAPs/a.webm")!
        precondition(DiscordExport.Favorite.originalMedia(tenor)?.absoluteString ==
                     "https://media.tenor.com/fooAAAPo/tenor.mp4")
        let stillLibrary = GIFLibrary(root: root.appendingPathComponent("stills"))
        for ext in ["gif", "png", "jpg", "webp"] {
            let file = root.appendingPathComponent("still." + ext)
            let bytes = try Data(contentsOf: file)
            let still = try await DiscordImport.convert(bytes, file: file, mime: "image/" + ext, extension: ext)
            precondition(GIFLibrary.isGIF(still) && !DiscordImport.animated(still))
            if ext == "gif" { precondition(bytes == still) }
            let failures = try await stillLibrary.syncFavorites([first], fetch: { _ in still }, progress: { _ in })
            precondition(failures == 0)
            _ = try await stillLibrary.syncFavorites([first], fetch: { _ in fatalError("Refetched still") }, progress: { _ in })
        }
        print("Signed originals, Tenor MP4, still GIF, PNG, JPEG, WebP and cache reuse passed")
        try DiscordExport.write(links, to: phone.favoritesURL)
        let failed = try await phone.syncFavorites(links, fetch: { link in
            if link.url == second.url { throw ImportError.unavailable }
            return converted
        }, progress: { _ in })
        precondition(failed == 1)
        let manual = try GIFLibrary.entry(for: gif, title: "Manual")
        try gif.write(to: mac.url(for: manual))
        try mac.commit(GIFManifest(items: [manual], updated: .now))
        let archive = root.appendingPathComponent("local.gifrelay")
        try mac.export(to: archive)
        let merged = try phone.install(from: archive)
        precondition(merged.items.count == 2 && merged.manualIDs?.contains(manual.id) == true)
        let retried = try await phone.syncFavorites(links, fetch: { link in
            precondition(link.url == second.url)
            return gif
        }, progress: { _ in })
        let result = try phone.read()
        precondition(retried == 0 && result.items.count == 2 && result.discordIndex?.count == 2)
        for item in result.items {
            let bytes = try Data(contentsOf: phone.url(for: item))
            precondition(DiscordImport.animated(bytes))
        }
        let interrupted = GIFLibrary(root: root.appendingPathComponent("interrupted"))
        try DiscordExport.write(links, to: interrupted.favoritesURL)
        try interrupted.saveCheckpoint(SyncCheckpoint())
        do {
            _ = try await interrupted.syncFavorites(links, checkpoint: interrupted.saveCheckpoint, fetch: { link in
                if link.url == second.url { throw URLError(.networkConnectionLost) }
                return gif
            }, progress: { _ in })
            fatalError("Connection loss must pause the sync")
        } catch let error as URLError {
            precondition(error.code == .networkConnectionLost)
        }
        let relaunched = GIFLibrary(root: interrupted.root)
        let point = try JSONDecoder().decode(SyncCheckpoint.self, from: Data(contentsOf: relaunched.checkpointURL))
        precondition(point.next == 1 && point.failed == 0)
        let remaining = try await relaunched.syncFavorites(DiscordExport.read(relaunched.favoritesURL),
            resume: point, fetch: { link in
                precondition(link.url == second.url)
                return converted
            }, progress: { precondition($0 == 2) })
        let restored = try relaunched.read()
        precondition(remaining == 0 && restored.items.count == 2)
        let ordered = GIFLibrary(root: root.appendingPathComponent("ordered"))
        _ = try await ordered.syncFavorites([second], fetch: { _ in gif }, progress: { _ in })
        _ = try await ordered.syncFavorites([first, second], fetch: { _ in converted }, progress: { _ in })
        let order = try ordered.read()
        precondition(order.items.map(\.id) == [first, second].compactMap { order.discordIndex?[$0.url] })
        print("Interrupted sync and checkpoint recovery passed")
        print("Link ordering, conversion, partial failure, manual merge, retry and deduplication passed")
    }
}
