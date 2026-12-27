import AppKit
import AVFoundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

@main
struct GifRelayMacApp: App {
    @StateObject private var model = MacLibrary()

    var body: some Scene {
        Window("GifRelay", id: "library") {
            MacLibraryView(model: model, wifiSync: model.wifiSync)
                .frame(minWidth: 500, minHeight: 325)
        }
        .defaultSize(width: 660, height: 460)
        .commands {
            CommandGroup(after: .newItem) {
                Button("Add GIF Files…") { model.chooseGIFs() }
                    .keyboardShortcut("o")
                    .disabled(model.busy || model.wifiSync.running)
                Button("Check Equibop Favorites") { model.checkEquibop() }
                    .disabled(model.busy || model.wifiSync.running)
                Button("Choose Discord App…") { model.chooseClient() }
                    .disabled(model.busy)
                Button("Use Running Discord Client") { model.useRunningClient() }
                    .disabled(model.busy)
                Button("Import Discord Export…") { model.chooseExport() }
                    .disabled(model.busy || model.wifiSync.running)
                Button("Save Library File…") { model.saveArchive() }
                    .disabled(!model.hasLibrary || model.busy || model.wifiSync.running)
            }
        }
    }
}

private struct MacLibraryView: View {
    @ObservedObject var model: MacLibrary
    @ObservedObject var wifiSync: WiFiSync
    @State private var query = ""

    private var filtered: [GIFEntry] {
        query.isEmpty ? model.entries : model.entries.filter { $0.title.localizedCaseInsensitiveContains(query) }
    }

    private func tile(_ title: String, @ViewBuilder preview: () -> some View) -> some View {
        VStack(spacing: 5) {
            preview()
                .frame(maxWidth: .infinity)
                .frame(height: 112)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 9))
                .clipShape(RoundedRectangle(cornerRadius: 9))
            Text(title).font(.callout).lineLimit(1)
        }
        .help(title)
    }

    var body: some View {
        VStack(spacing: 0) {
            if model.entries.isEmpty && model.links.isEmpty && model.busy {
                ProgressView(model.status ?? "Loading…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if model.entries.isEmpty && model.links.isEmpty {
                ContentUnavailableView("No GIFs yet", systemImage: "photo.on.rectangle", description:
                    Text("Refresh to load your favorites from Discord."))
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 132), spacing: 12)], spacing: 14) {
                        ForEach(model.links.filter { query.isEmpty || DiscordExport.title($0).localizedCaseInsensitiveContains(query) }, id: \.url) { link in
                            tile(DiscordExport.title(link)) {
                                VisibleThumbnail { FavoritePreview(favorite: link).id(link.src) }
                            }
                        }
                        if let library = model.library {
                            ForEach(filtered) { entry in
                                tile(entry.title) { GIFThumbnail(url: library.url(for: entry)) }
                            }
                        }
                    }
                    .padding(14)
                }
                .searchable(text: $query, placement: .toolbar, prompt: "Find GIFs")
            }
            Divider()
            HStack(spacing: 8) {
                if model.busy || wifiSync.connecting {
                    ProgressView().controlSize(.small)
                }
                Text(wifiSync.status ?? model.status ?? "Ready")
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                Spacer()
                if let fraction = wifiSync.fraction, wifiSync.running {
                    ProgressView(value: fraction).frame(width: 70)
                }
                Text("\(model.entries.count) files · \(model.links.count) links").monospacedDigit().foregroundStyle(.secondary)
            }
            .font(.callout)
            .padding(.horizontal, 13)
            .frame(minHeight: 34)
            .background(.bar)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                HStack(spacing: 8) {
                    Button { model.refresh() } label: {
                        Label("Refresh from Discord", systemImage: "arrow.clockwise")
                    }
                    .disabled(model.busy || wifiSync.running)
                    Button {
                        if wifiSync.running { wifiSync.stop() }
                        else { model.prepareSync() }
                    } label: {
                        Label(wifiSync.running ? "Stop Sync" : "Wi-Fi Sync",
                              systemImage: wifiSync.running ? "stop.circle" : "wifi")
                    }
                    .disabled(model.busy || model.links.isEmpty)
                }
                .labelStyle(.titleAndIcon)
                .padding(.horizontal, 8)
                .fixedSize(horizontal: true, vertical: false)
            }
        }
        .toolbarRole(.editor)
        .sheet(isPresented: Binding(get: { wifiSync.requestingDevice != nil }, set: { value in
            if !value, wifiSync.requestingDevice != nil { wifiSync.stop() }
        })) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Send favorite links to this device?").font(.headline)
                Text(verbatim: wifiSync.requestingDevice ?? "").lineLimit(3)
                HStack {
                    Spacer()
                    Button("No", role: .cancel) { wifiSync.stop() }.keyboardShortcut(.cancelAction)
                    Button("Yes") { wifiSync.approve() }.keyboardShortcut(.defaultAction)
                }
            }
            .padding(20)
            .frame(width: 330)
        }
        .task { model.load() }
    }
}

private struct FavoritePreview: View {
    let favorite: DiscordExport.Favorite
    @State private var media: PreviewMedia?
    @State private var failed = false
    @State private var attempt = 0

    var body: some View {
        ZStack {
            if let media {
                if let video = media.video {
                    LoopingVideo(url: video)
                } else {
                    InlineImage(url: media.file, mode: .fit)
                }
            } else if failed {
                Button("Retry preview", systemImage: "arrow.clockwise") { attempt += 1 }
                    .buttonStyle(.borderless)
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .task(id: attempt) {
            guard media == nil else { return }
            failed = false
            do { try await Task.sleep(for: .milliseconds(90)) } catch { return }
            let result = await PreviewLoader.load(favorite)
            guard !Task.isCancelled else { return }
            media = result
            failed = result == nil
        }
    }
}

private struct LoopingVideo: NSViewRepresentable {
    @Environment(\.scenePhase) private var phase
    let url: URL

    final class PlayerView: NSView {
        let player = AVQueuePlayer()
        var loop: AVPlayerLooper?

        override func makeBackingLayer() -> CALayer { AVPlayerLayer(player: player) }
    }

    func makeNSView(context: Context) -> PlayerView {
        let view = PlayerView()
        view.wantsLayer = true
        view.player.isMuted = true
        view.loop = AVPlayerLooper(player: view.player, templateItem: AVPlayerItem(url: url))
        return view
    }

    func updateNSView(_ view: PlayerView, context: Context) {
        if phase == .active { view.player.play() } else { view.player.pause() }
    }

    static func dismantleNSView(_ view: PlayerView, coordinator: ()) {
        view.player.pause()
        view.loop?.disableLooping()
        view.player.removeAllItems()
    }
}

// Keep compressed files only. Eviction removes the temporary file once its last tile disappears.
private final class PreviewMedia {
    let file: URL
    let video: URL?

    init(download: URL, videoExtension: String?) throws {
        file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            .appendingPathExtension(videoExtension ?? "image")
        video = videoExtension == nil ? nil : file
        try FileManager.default.moveItem(at: download, to: file)
    }

    deinit { try? FileManager.default.removeItem(at: file) }
}

enum PreviewLoader {
    private static let cache: NSCache<NSString, PreviewMedia> = {
        let cache = NSCache<NSString, PreviewMedia>()
        cache.totalCostLimit = 48 * 1024 * 1024
        return cache
    }()
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpMaximumConnectionsPerHost = 4
        configuration.timeoutIntervalForResource = 25
        configuration.urlCache = nil
        configuration.httpShouldSetCookies = false
        return URLSession(configuration: configuration)
    }()

    static func candidates(_ favorite: DiscordExport.Favorite) -> [URL] {
        var urls = [URL]()
        for url in favorite.mediaURLs {
            if url.host == "media.discordapp.net", url.path.hasPrefix("/attachments/"),
               var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) {
                // Keep the original signed link for fallback and Wi-Fi transfer.
                var items = (parts.queryItems ?? []).filter { !["width", "height", "format", "animated"].contains($0.name) }
                items += [URLQueryItem(name: "width", value: "320"), URLQueryItem(name: "format", value: "webp"),
                          URLQueryItem(name: "animated", value: "false")]
                parts.queryItems = items
                if let still = parts.url { urls.append(still) }
            }
            if let original = DiscordExport.Favorite.originalMedia(url) { urls.append(original) }
            urls.append(url)
        }
        return urls
    }

    // A Discord attachment's unsigned permalink can return 404 even when its signed source works.
    // Check the source first, then require a definitive failure from every preview alternative.
    static func unavailable(_ favorites: [DiscordExport.Favorite]) async -> Set<String> {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.timeoutIntervalForResource = 8
        config.urlCache = nil
        let probe = URLSession(configuration: config)
        defer { probe.invalidateAndCancel() }
        return await withTaskGroup(of: String?.self) { group in
            var missing = Set<String>()
            var active = 0
            for favorite in favorites {
                guard !favorite.expiredAttachment, let url = URL(string: favorite.url), isAttachment(url) else { continue }
                if active == 12 {
                    if let result = await group.next() ?? nil { missing.insert(result) }
                    active -= 1
                }
                active += 1
                group.addTask {
                    let urls = candidates(favorite)
                    guard urls.allSatisfy(isAttachment), !urls.isEmpty else { return nil }
                    let source = urls.first { $0.absoluteString == favorite.src } ?? url
                    var request = URLRequest(url: source)
                    request.httpMethod = "HEAD"
                    do {
                        guard let head = try await probe.data(for: request).1 as? HTTPURLResponse,
                              [404, 410, 415].contains(head.statusCode) else { return nil }
                        var gone = false
                        for candidate in urls {
                            let (file, response) = try await probe.download(from: candidate)
                            defer { try? FileManager.default.removeItem(at: file) }
                            guard let http = response as? HTTPURLResponse, http.url == candidate,
                                  [404, 410, 415].contains(http.statusCode) else { return nil }
                            if http.statusCode == 410 || (http.statusCode == 404 &&
                                (try? String(contentsOf: file, encoding: .utf8))?.contains("This content is no longer available") == true) {
                                gone = true
                            }
                        }
                        return gone ? favorite.url : nil
                    } catch { return nil }
                }
            }
            for await result in group {
                if let result { missing.insert(result) }
            }
            return missing
        }
    }

    private static func isAttachment(_ url: URL) -> Bool {
        url.scheme == "https" && ["cdn.discordapp.com", "media.discordapp.net"].contains(url.host)
            && url.path.hasPrefix("/attachments/")
    }

    fileprivate static func load(_ favorite: DiscordExport.Favorite) async -> PreviewMedia? {
        let key = (favorite.src ?? favorite.url) as NSString
        if let media = cache.object(forKey: key) { return media }
        let urls = favorite.mediaURLs.flatMap { url in
            [DiscordExport.Favorite.originalMedia(url), url].compactMap { $0 }
        }
        for url in urls {
            guard !Task.isCancelled else { return nil }
            do {
                let (file, response) = try await session.download(from: url)
                defer { try? FileManager.default.removeItem(at: file) }
                guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                      http.url?.scheme == "https",
                      let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                      size > 0, size <= GIFLibrary.maxGIF, !Task.isCancelled else { continue }
                var videoExtension: String?
                if let source = CGImageSourceCreateWithURL(file as CFURL, nil), CGImageSourceGetCount(source) > 0 {
                    videoExtension = nil
                } else if http.mimeType?.hasPrefix("video/") == true || ["mp4", "mov", "m4v"].contains(url.pathExtension.lowercased()) {
                    videoExtension = url.pathExtension.lowercased() == "mov" ? "mov" : "mp4"
                } else { continue }
                let media = try PreviewMedia(download: file, videoExtension: videoExtension)
                if let video = media.video {
                    guard try await AVURLAsset(url: video).load(.isPlayable) else { continue }
                }
                cache.setObject(media, forKey: key, cost: size)
                return media
            } catch { continue }
        }
        return nil
    }

}

@MainActor
private final class MacLibrary: ObservableObject {
    @Published private(set) var library: GIFLibrary?
    @Published private(set) var entries: [GIFEntry] = []
    @Published private(set) var links: [DiscordExport.Favorite] = []
    @Published private(set) var busy = false
    @Published private(set) var hasLibrary = false
    @Published private(set) var status: String?
    private let discord = DiscordDesktop()
    let wifiSync = WiFiSync(role: .sender)

    func load() {
        do {
            let local = try GIFLibrary.local()
            library = local
            let manifest = try local.read()
            entries = manifest.items
            hasLibrary = !entries.isEmpty
            if FileManager.default.fileExists(atPath: local.favoritesURL.path) {
                let saved = try DiscordExport.read(local.favoritesURL)
                let defaults = UserDefaults.standard
                if saved.contains(where: { $0.expiredAttachment }) {
                    run("Refreshing Discord links…") {
                        try await self.refreshExpired(saved, library: local)
                    }
                } else if let modified = try local.favoritesURL.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                   modified == defaults.object(forKey: "checkedSignedFavoritesDate") as? Date {
                    let hidden = Set(defaults.stringArray(forKey: "unavailableAttachments") ?? [])
                    links = saved.filter { !hidden.contains($0.url) }
                } else {
                    run("Checking Discord attachments…") {
                        await self.filterUnavailable(saved, file: local.favoritesURL)
                    }
                }
            }
        } catch { status = error.localizedDescription }
    }

    func chooseClient() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.message = "Choose a trusted Discord Electron app. GifRelay reads Equibop locally. Other clients open with a separate profile."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard DiscordClient(url) != nil else {
            status = "This app isn’t an Electron runtime. Open the client and use File → Use Running Discord Client."
            return
        }
        discord.select(url)
        status = "Using " + url.lastPathComponent
    }

    func useRunningClient() {
        discord.select(nil)
        do { status = "Using " + (try discord.client()).url.lastPathComponent }
        catch { status = error.localizedDescription }
    }

    func checkEquibop() {
        run("Checking local Equibop favorites…") {
            let count = try await Task.detached(priority: .userInitiated) {
                try EquibopFavorites.read().count
            }.value
            self.status = "Found \(count) Equibop favorites. No downloads."
        }
    }

    func refresh() {
        guard let library else { return }
        run("Reading Discord favorites…") {
            let favorites = try await self.discord.favorites()
            try await self.importFavorites(favorites, library: library)
        }
    }

    func chooseGIFs() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.gif]
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK, let library else { return }
        run("Adding GIFs…") {
            let previous = try library.read()
            var saved = previous.items
            var manuallyAdded = previous.manualIDs ?? Set(saved.map(\.id))
            var unavailable = 0
            for file in panel.urls {
                do {
                    let count = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                    guard (1...GIFLibrary.maxGIF).contains(count) else { throw LibraryError.invalidGIF }
                    let data = try Data(contentsOf: file, options: .mappedIfSafe)
                    let entry = try GIFLibrary.entry(for: data, title: file.deletingPathExtension().lastPathComponent)
                    if !saved.contains(where: { $0.id == entry.id }) {
                        try self.store(data, entry: entry, alongside: saved, in: library)
                        saved.append(entry)
                    }
                    manuallyAdded.insert(entry.id)
                } catch { unavailable += 1 }
            }
            try self.commit(saved, in: library, discordIndex: previous.discordIndex ?? [:], manualIDs: manuallyAdded)
            self.status = unavailable == 0 ? "GIF files added." : "\(unavailable) files couldn’t be added."
        }
    }

    func chooseExport() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let file = panel.url, let library else { return }
        run("Reading Discord export…") {
            try await self.importFavorites(DiscordExport.read(file), library: library)
        }
    }

    private func importFavorites(_ favorites: [DiscordExport.Favorite], library: GIFLibrary) async throws {
        let links = try DiscordExport.normalized(favorites)
        try DiscordExport.write(links, to: library.favoritesURL)
        status = "Checking Discord attachments…"
        await filterUnavailable(links, file: library.favoritesURL)
    }

    private func filterUnavailable(_ favorites: [DiscordExport.Favorite], file: URL) async {
        let modified = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        let missing = await PreviewLoader.unavailable(favorites)
        UserDefaults.standard.set(Array(missing), forKey: "unavailableAttachments")
        UserDefaults.standard.set(modified, forKey: "checkedSignedFavoritesDate")
        links = favorites.filter { !missing.contains($0.url) }
        status = missing.isEmpty ? "Ready" : "Skipped \(missing.count) unavailable attachments."
    }

    private func store(_ data: Data, entry: GIFEntry, alongside saved: [GIFEntry], in library: GIFLibrary) throws {
        if saved.contains(where: { $0.id == entry.id }) { return }
        guard saved.count < GIFLibrary.maxEntries,
              saved.reduce(entry.bytes, { $0 + $1.bytes }) <= GIFLibrary.maxLibrary else { throw ImportError.libraryFull }
        try FileManager.default.createDirectory(at: library.root, withIntermediateDirectories: true)
        try data.write(to: library.url(for: entry), options: .atomic)
    }

    private func commit(_ entries: [GIFEntry], in library: GIFLibrary,
                        discordIndex: [String: String], manualIDs: Set<String>) throws {
        try library.commit(GIFManifest(items: entries, updated: .now, discordIndex: discordIndex, manualIDs: manualIDs))
        self.entries = entries
        hasLibrary = true
    }

    private func refreshExpired(_ saved: [DiscordExport.Favorite], library: GIFLibrary) async throws {
        // Equibop can refresh silently. Other clients may open a sign-in window,
        // so only connect to those through the explicit Refresh action.
        if (try? discord.client().id) == "org.equicord.equibop",
           let current = try? await discord.favorites() {
            let renewed = DiscordExport.renewing(saved, from: current)
            try await importFavorites(renewed, library: library)
        } else {
            await filterUnavailable(saved, file: library.favoritesURL)
        }
        if links.contains(where: { $0.expiredAttachment }) {
            status = "Some links expired. Open Favorites in Discord, then click Refresh from Discord."
        }
    }

    func prepareSync() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        run("Preparing links…") {
            if self.links.contains(where: { $0.expiredAttachment }), let library = self.library {
                try await self.refreshExpired(DiscordExport.read(library.favoritesURL), library: library)
            }
            try DiscordExport.write(self.links, to: url)
            self.wifiSync.start(archive: url)
            self.status = nil
        }
    }

    func saveArchive() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Favorites.gifrelay"
        panel.allowedContentTypes = [UTType(filenameExtension: "gifrelay") ?? .data]
        guard panel.runModal() == .OK, let url = panel.url else { return }

        guard let library else { return }
        run("Preparing library…") {
            try await Task.detached(priority: .userInitiated) { try library.export(to: url) }.value
            self.status = "Saved \(url.lastPathComponent)."
        }
    }

    private func run(_ label: String, work: @escaping () async throws -> Void) {
        guard !busy, !wifiSync.running else { return }
        wifiSync.stop()
        busy = true
        status = label
        Task {
            defer { busy = false }
            do { try await work() }
            catch is CancellationError { status = nil }
            catch {
                status = error.localizedDescription
            }
        }
    }
}
