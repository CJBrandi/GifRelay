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
        model.active = true
        model.refresh()
    }

    override func didResignActive(with conversation: MSConversation) {
        super.didResignActive(with: conversation)
        model.active = false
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
                    self.requestPresentationStyle(.compact)
                }
            }
        }
    }
}

@MainActor
private final class MessagesLibraryModel: ObservableObject {
    @Published var status: String?
    @Published var active = true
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
        VStack(spacing: 8) {
            TextField("Search GIFs", text: $query)
                .textFieldStyle(.roundedBorder)
            if let status = model.status {
                Text(status).font(.footnote).foregroundStyle(.secondary)
            }
            ScrollView {
                if let library = model.library, !model.entries.isEmpty {
                    let results = query.isEmpty ? model.entries :
                        model.entries.filter { $0.title.localizedCaseInsensitiveContains(query) }
                    if results.isEmpty {
                        Text("No matching GIFs").font(.subheadline).foregroundStyle(.secondary)
                    } else if model.active {
                        GIFGrid(entries: results, library: library, inMessages: true, select: select)
                            .id(query)
                            .disabled(model.attaching)
                    }
                } else if model.status == nil {
                    Text("Open GifRelay to sync or import GIFs.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .scrollDismissesKeyboard(.immediately)
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .background(RelayTheme.canvas.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .tint(RelayTheme.mint)
    }
}
