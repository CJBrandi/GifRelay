import Foundation

@main
struct OfflineSync {
    @MainActor
    static func transfer(_ source: URL, to destination: URL) throws {
        let json = try Data(contentsOf: source)
        let output = OutputStream.toMemory()
        let sender = try BluetoothArchive(send: source, size: json.count, output: output)
        output.open()
        sender.stream(output, handle: .hasSpaceAvailable)
        sender.stream(output, handle: .hasSpaceAvailable)
        let packet = output.property(forKey: .dataWrittenToMemoryStreamKey) as! Data
        precondition(packet.count == json.count + 8 && packet.dropFirst(8) == json)
        let input = InputStream(data: packet)
        let receiver = try BluetoothArchive(receiveAt: destination, input: input)
        input.open()
        receiver.stream(input, handle: .hasBytesAvailable)
        let received = try Data(contentsOf: destination)
        precondition(received == json)
        receiver.cancel()
        sender.cancel()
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
        let gif = try Data(contentsOf: root.appendingPathComponent("sample.gif"))
        let video = root.appendingPathComponent("sample.mp4")
        let converted = try await DiscordImport.convert(Data(contentsOf: video), file: video,
                                                        mime: "video/mp4", extension: "mp4")
        precondition(DiscordImport.animated(converted))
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
        print("Link ordering, conversion, partial failure, manual merge, retry and deduplication passed")
    }
}
