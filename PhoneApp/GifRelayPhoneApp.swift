import SwiftUI
import UniformTypeIdentifiers

@main
struct GifRelayPhoneApp: App {
    var body: some Scene {
        WindowGroup {
            PhoneLibraryView()
                .preferredColorScheme(.dark)
        }
    }
}

@MainActor
private struct PhoneLibraryView: View {
    @StateObject private var nearby = BluetoothSync(role: .receiver)
    @State private var library: GIFLibrary?
    @State private var manifest: GIFManifest?
    @State private var importing = false
    @State private var saving = false
    @State private var canResume = false
    @State private var status: String?

    private var items: [GIFEntry] { manifest?.items ?? [] }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                RelayHeading(title: "GifRelay", detail: "Your GIFs, ready in Messages")
                syncPanel
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("On this iPhone").font(.title3.bold())
                        Spacer()
                        Text("\(items.count) GIFs").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    if let library, !items.isEmpty {
                        GIFGrid(entries: items, library: library)
                    } else {
                        RelayEmpty(title: "No GIFs saved yet", detail: "Sync with your Mac to fill your library.",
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
            Label("Sync from Mac", systemImage: "laptopcomputer.and.iphone").font(.headline)
            Text("Start Bluetooth Sync on your Mac. This iPhone downloads the GIFs from the links it receives.")
                .font(.subheadline).foregroundStyle(.secondary)
            if saving {
                ProgressView()
            } else if nearby.running {
                if let code = nearby.code {
                    Text(code).font(.system(.largeTitle, design: .monospaced).bold())
                        .foregroundStyle(RelayTheme.mint)
                        .accessibilityLabel(code.map(String.init).joined(separator: " "))
                } else if !nearby.connecting {
                    ForEach(nearby.peers) { peer in
                        Button {
                            nearby.connect(to: peer)
                        } label: {
                            Label(peer.name, systemImage: "laptopcomputer")
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.borderedProminent)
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
        Button("Find My Mac", systemImage: "antenna.radiowaves.left.and.right") {
            status = nil
            nearby.start()
        }
        .buttonStyle(.borderedProminent)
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
            nearby.finishReceiving(.success(links.count))
            download(library)
        } catch {
            nearby.finishReceiving(.failure(error))
            status = error.localizedDescription
        }
    }

    private func download(_ library: GIFLibrary) {
        saving = true
        status = "Preparing downloads…"
        Task {
            defer { saving = false; reload() }
            do {
                let links = try DiscordExport.read(library.favoritesURL)
                let failed = try await library.syncFavorites(links) { current in
                    await MainActor.run { status = "Processing favorite \(current) of \(links.count)…" }
                }
                status = "\(links.count - failed) favorites available offline. \(failed) unavailable."
            } catch {
                status = error.localizedDescription
            }
        }
    }

    private func install(_ url: URL) {
        guard let library, !saving else { return }
        nearby.stop()
        saving = true
        status = nil
        Task {
            defer { saving = false }
            do {
                let installed = try await Task.detached(priority: .userInitiated) {
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer {
                        if scoped { url.stopAccessingSecurityScopedResource() }
                    }
                    return try library.install(from: url)
                }.value
                manifest = installed
                status = "Saved \(installed.items.count) GIFs on this iPhone."
            } catch {
                status = error.localizedDescription
            }
        }
    }
}
