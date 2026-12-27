import SwiftUI
import UniformTypeIdentifiers

@main
struct GifRelayPhoneApp: App {
    @UIApplicationDelegateAdaptor(SyncDelegate.self) private var delegate

    var body: some Scene {
        WindowGroup {
            PhoneLibraryView()
                .preferredColorScheme(.dark)
        }
    }
}

@MainActor
private struct PhoneLibraryView: View {
    @StateObject private var nearby = WiFiSync(role: .receiver)
    @State private var library: GIFLibrary?
    @State private var manifest: GIFManifest?
    @State private var showingPrivacy = false
    @State private var importing = false
    @State private var pendingImports: [URL] = []
    @Environment(\.scenePhase) private var phase
    @ObservedObject private var sync = BackgroundSync.shared
    private var saving: Bool { sync.running || sync.installing }
    @State private var canResume = false
    private var status: String? {
        get { sync.status }
        nonmutating set { sync.status = newValue }
    }

    private var items: [GIFEntry] { manifest?.items ?? [] }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    RelayHeading(title: "GifRelay", detail: "Your GIFs, ready in Messages")
                    Button("Privacy") { showingPrivacy = true }
                        .font(.footnote)
                }
                syncPanel
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("On this device").font(.title3.bold())
                        Spacer()
                        Text("\(items.count) GIFs").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    if let library, !items.isEmpty {
                        GIFGrid(entries: items, library: library)
                    } else {
                        RelayEmpty(title: "No GIFs saved yet", detail: "Sync with your computer to fill your library.",
                                   symbol: "photo.stack")
                            .background(RelayTheme.panel, in: RoundedRectangle(cornerRadius: 18))
                    }
                }
                Text("In a Messages conversation, open + → GifRelay and tap a GIF to attach it.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .padding(20)
            .frame(maxWidth: 680)
            .frame(maxWidth: .infinity)
        }
        .background(RelayTheme.canvas.ignoresSafeArea())
        .tint(RelayTheme.mint)
        .task {
            reload()
            nearby.receive = { url in receive(url) }
        }
        .onChange(of: phase, initial: true) {
            if phase == .active {
                reload()
                installNext()
                sync.resumeIfNeeded()
            }
        }
        .onChange(of: sync.running) { if !sync.running { reload(); installNext() } }
        .sheet(isPresented: $showingPrivacy) {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if let url = Bundle.main.url(forResource: "Privacy", withExtension: "txt"),
                           let policy = try? String(contentsOf: url, encoding: .utf8) {
                            Text(policy).textSelection(.enabled)
                        }
                        Link("Contact support", destination: URL(string: "https://github.com/CJBrandi/GifRelay/issues")!)
                    }
                    .padding()
                }
                .navigationTitle("Privacy Policy")
                .toolbar { Button("Done") { showingPrivacy = false } }
            }
        }
        .onOpenURL { url in install(url) }
        .fileImporter(isPresented: $importing,
                      allowedContentTypes: [UTType(exportedAs: "com.cjbrandi.gifrelay.library")]) { result in
            switch result {
            case .success(let url): install(url)
            case .failure(let error): status = error.localizedDescription
            }
        }
    }

    private var syncPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Sync from computer", systemImage: "laptopcomputer.and.iphone").font(.headline)
            Text("Start Wi-Fi Sync on your computer. This device downloads the GIFs from the links it receives.")
                .font(.subheadline).foregroundStyle(.secondary)
            if saving {
                ProgressView()
            } else if nearby.running {
                if !nearby.connecting {
                    ForEach(nearby.peers) { peer in
                        Button {
                            nearby.connect(to: peer)
                        } label: {
                            Label(peer.name, systemImage: "laptopcomputer")
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.borderedProminent).foregroundStyle(RelayTheme.canvas)
                    }
                }
                Button("Stop Sync") { nearby.stop() }.buttonStyle(.bordered)
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack { syncButton; importButton }
                    VStack(alignment: .leading) { syncButton; importButton }
                }
            }
            if canResume && !saving && !nearby.running, let library {
                Button("Retry Downloads") { download(library) }
            }
            if sync.running && !pendingImports.isEmpty {
                Text("Your library file will import when this sync finishes.").font(.footnote)
            }
            if let fraction = nearby.fraction, !saving { ProgressView(value: fraction) }
            if let message = status ?? nearby.status {
                Text(message).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RelayTheme.panel, in: RoundedRectangle(cornerRadius: 18))
    }

    private var syncButton: some View {
        Button("Find My Computer", systemImage: "wifi") {
            status = nil
            nearby.start()
        }
        .buttonStyle(.borderedProminent).foregroundStyle(RelayTheme.canvas)
        .disabled(library == nil)
    }

    private var importButton: some View {
        Button("Import Library", systemImage: "folder") { importing = true }
            .buttonStyle(.bordered)
            .disabled(library == nil)
    }

    private func reload() {
        do {
            let local = try GIFLibrary.local()
            library = local
            manifest = try local.read()
            canResume = FileManager.default.fileExists(atPath: local.favoritesURL.path)
        } catch {
            status = error.localizedDescription
        }
    }

    private func receive(_ url: URL) {
        defer { try? FileManager.default.removeItem(at: url) }
        do {
            guard let library, !saving else { throw LibraryError.storage }
            let links = try DiscordExport.read(url)
            try DiscordExport.write(links, to: library.favoritesURL)
            try sync.start(library, links: links)
            nearby.finishReceiving(.success(links.count))
        } catch {
            nearby.finishReceiving(.failure(error))
            status = error.localizedDescription
        }
    }

    private func download(_ library: GIFLibrary) {
        do {
            try sync.start(library, links: DiscordExport.read(library.favoritesURL))
        } catch {
            status = error.localizedDescription
        }
    }

    private func install(_ url: URL) {
        pendingImports.append(url)
        installNext()
    }

    private func installNext() {
        guard phase == .active, !saving, let library, !pendingImports.isEmpty else { return }
        let url = pendingImports.removeFirst()
        nearby.stop()
        sync.installing = true
        status = nil
        Task {
            do {
                let installed = try await Task.detached(priority: .userInitiated) {
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer {
                        if scoped { url.stopAccessingSecurityScopedResource() }
                        Self.removeInboxCopy(url)
                    }
                    return try library.install(from: url)
                }.value
                manifest = installed
                status = "Saved \(installed.items.count) GIFs on this device."
            } catch {
                status = error.localizedDescription
            }
            sync.installing = false
            if pendingImports.isEmpty { sync.resumeIfNeeded() } else { installNext() }
        }
    }

    // iOS copies opened files into Documents/Inbox and leaves cleanup to the app.
    nonisolated private static func removeInboxCopy(_ url: URL) {
        let inbox = URL.documentsDirectory.appendingPathComponent("Inbox").resolvingSymlinksInPath().path + "/"
        guard url.resolvingSymlinksInPath().path.hasPrefix(inbox) else { return }
        try? FileManager.default.removeItem(at: url)
    }
}
