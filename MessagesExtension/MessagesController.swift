import Messages
import SwiftUI

final class MessagesController: MSMessagesAppViewController {
    private let model = MessagesLibraryModel()

    override func viewDidLoad() {
        super.viewDidLoad()
        let host = UIHostingController(rootView: MessagesLibraryView(model: model) { [weak self] entry in
            self?.attach(entry)
        })
        addChild(host)
        view.addSubview(host.view)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            host.view.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        view.backgroundColor = UIColor(RelayTheme.canvas)
        host.didMove(toParent: self)
    }

    override func willBecomeActive(with conversation: MSConversation) {
        super.willBecomeActive(with: conversation)
        model.refresh()
    }

    private func attach(_ entry: GIFEntry) {
        guard !model.attaching, let library = model.library, let conversation = activeConversation else { return }
        let file = library.url(for: entry)
        guard FileManager.default.fileExists(atPath: file.path) else {
            model.refresh()
            model.status = "This GIF is no longer in your library."
            return
        }
        model.attaching = true
        model.status = nil
        conversation.insertAttachment(file, withAlternateFilename: "Favorite.gif") { [weak self] error in
            Task { @MainActor in
                guard let self else { return }
                self.model.attaching = false
                if let error {
                    self.model.status = error.localizedDescription
                } else {
                    self.model.status = "GIF attached. Tap Send in Messages."
                    self.requestPresentationStyle(.compact)
                }
            }
        }
    }
}

@MainActor
private final class MessagesLibraryModel: ObservableObject {
    @Published var status: String?
    @Published var attaching = false
    @Published private(set) var entries: [GIFEntry] = []
    private(set) var library: GIFLibrary?

    func refresh() {
        status = nil
        do {
            let local = try GIFLibrary.local()
            library = local
            entries = try local.read().items
        } catch {
            status = error.localizedDescription
        }
    }
}

private struct MessagesLibraryView: View {
    @ObservedObject var model: MessagesLibraryModel
    let select: (GIFEntry) -> Void
    @State private var query = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                RelayHeading(title: "GifRelay", detail: model.entries.isEmpty ? nil : "Tap a GIF to attach it")
                if let status = model.status {
                    Text(status).font(.footnote).foregroundStyle(.secondary)
                }
                if let library = model.library, !model.entries.isEmpty {
                    TextField("Search GIFs", text: $query)
                        .textFieldStyle(.roundedBorder)
                    let results = query.isEmpty ? model.entries :
                        model.entries.filter { $0.title.localizedCaseInsensitiveContains(query) }
                    if results.isEmpty {
                        Text("No matching GIFs").font(.subheadline).foregroundStyle(.secondary)
                    } else {
                        GIFGrid(entries: results, library: library, select: select)
                            .disabled(model.attaching)
                    }
                } else {
                    RelayEmpty(title: "No saved GIFs", detail: "Open GifRelay on your iPhone to sync from your Mac.",
                               symbol: "photo.stack")
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .background(RelayTheme.canvas.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .tint(RelayTheme.mint)
    }
}
