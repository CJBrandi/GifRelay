import AppKit
import SwiftUI
import UniformTypeIdentifiers

@main
struct GifRelayMacApp: App {
    @StateObject private var model = MacLibrary()

    var body: some Scene {
        Window("GifRelay", id: "library") {
            MacLibraryView(model: model, bluetooth: model.bluetooth)
                .frame(minWidth: 500, minHeight: 325)
        }
        .defaultSize(width: 660, height: 460)
        .commands {
            CommandGroup(after: .newItem) {
                Button("Add GIF Files…") { model.chooseGIFs() }
                    .keyboardShortcut("o")
                    .disabled(model.busy || model.bluetooth.running)
                Button("Check Equibop Favorites") { model.checkEquibop() }
                    .disabled(model.busy || model.bluetooth.running)
                Button("Choose Discord App…") { model.chooseClient() }
                    .disabled(model.busy)
                Button("Use Running Discord Client") { model.useRunningClient() }
                    .disabled(model.busy)
                Button("Import Discord Export…") { model.chooseExport() }
                    .disabled(model.busy || model.bluetooth.running)
                Button("Save Library File…") { model.saveArchive() }
                    .disabled(!model.hasLibrary || model.busy || model.bluetooth.running)
            }
        }
    }
}

private struct MacLibraryView: View {
    @ObservedObject var model: MacLibrary
    @ObservedObject var bluetooth: BluetoothSync
    @State private var pin = ""
    @State private var query = ""

    private var filtered: [GIFEntry] {
        query.isEmpty ? model.entries : model.entries.filter { $0.title.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        VStack(spacing: 0) {
            if model.entries.isEmpty && model.links.isEmpty {
                ContentUnavailableView("No GIFs yet", systemImage: "photo.on.rectangle", description:
                    Text("Refresh to load your favorites from Discord."))
            } else {
                List {
                    ForEach(model.links.filter { query.isEmpty || DiscordExport.title($0).localizedCaseInsensitiveContains(query) }, id: \.url) { link in
                        Label(DiscordExport.title(link), systemImage: "link").lineLimit(1)
                    }
                    ForEach(filtered) { entry in
                        HStack(spacing: 12) {
                            if let library = model.library {
                                GIFThumbnail(url: library.url(for: entry))
                                    .frame(width: 44, height: 34)
                                    .clipShape(RoundedRectangle(cornerRadius: 4))
                                    .accessibilityHidden(true)
                            }
                            Text(entry.title).lineLimit(1)
                        }
                        .padding(.vertical, 2)
                    }
                }
                .listStyle(.inset)
                .searchable(text: $query, placement: .toolbar, prompt: "Find GIFs")
            }
            Divider()
            HStack(spacing: 8) {
                if model.busy || bluetooth.connecting {
                    ProgressView().controlSize(.small)
                }
                Text(bluetooth.status ?? model.status ?? "Ready")
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                Spacer()
                if let fraction = bluetooth.fraction, bluetooth.running {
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
                    .disabled(model.busy || bluetooth.running)
                    Button {
                        if bluetooth.running { bluetooth.stop() }
                        else { model.prepareSync() }
                    } label: {
                        Label(bluetooth.running ? "Stop Sync" : "Bluetooth Sync",
                              systemImage: bluetooth.running ? "stop.circle" : "antenna.radiowaves.left.and.right")
                    }
                    .disabled(model.busy || model.links.isEmpty)
                }
                .labelStyle(.titleAndIcon)
                .fixedSize(horizontal: true, vertical: false)
            }
        }
        .toolbarRole(.editor)
        .onChange(of: bluetooth.prompt) { _, _ in pin = "" }
        .sheet(isPresented: Binding(get: { bluetooth.prompt }, set: { value in
            if !value, bluetooth.prompt { bluetooth.stop() }
        })) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Connect iPhone").font(.headline)
                Text(bluetooth.status ?? "Enter the code shown on your iPhone.")
                TextField("Six-digit code", text: $pin).textFieldStyle(.roundedBorder)
                HStack {
                    Spacer()
                    Button("Cancel", role: .cancel) { bluetooth.stop() }.keyboardShortcut(.cancelAction)
                    Button("Connect") { bluetooth.approve(code: pin) }.keyboardShortcut(.defaultAction)
                        .disabled(pin.utf8.count != 6 || !pin.utf8.allSatisfy { (48...57).contains($0) })
                }
            }
            .padding(20)
            .frame(width: 330)
        }
        .task { model.load() }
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
    let bluetooth = BluetoothSync(role: .sender)

    func load() {
        do {
            let local = try GIFLibrary.local()
            library = local
            let manifest = try local.read()
            entries = manifest.items
            hasLibrary = !entries.isEmpty
            if FileManager.default.fileExists(atPath: local.favoritesURL.path) {
                links = try DiscordExport.read(local.favoritesURL)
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
            try self.importFavorites(favorites, library: library)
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
            try self.importFavorites(DiscordExport.read(file), library: library)
        }
    }

    private func importFavorites(_ favorites: [DiscordExport.Favorite], library: GIFLibrary) throws {
        let links = try DiscordExport.normalized(favorites)
        try DiscordExport.write(links, to: library.favoritesURL)
        self.links = links
        status = "Ready to send \(links.count) links. Local files use Save Library File."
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

    func prepareSync() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        run("Preparing links…") {
            try DiscordExport.write(self.links, to: url)
            self.bluetooth.start(archive: url)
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
        guard !busy, !bluetooth.running else { return }
        bluetooth.stop()
        busy = true
        status = label
        Task {
            defer { busy = false }
            do { try await work() }
            catch {
                status = error.localizedDescription
            }
        }
    }
}
