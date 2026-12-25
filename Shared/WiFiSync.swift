import Combine
import Foundation
import Network
#if os(iOS)
import UIKit
#endif

@MainActor
final class WiFiSync: ObservableObject {
    enum Role { case sender, receiver }
    struct Peer: Identifiable {
        let id: NWEndpoint
        let name: String
    }

    @Published private(set) var peers: [Peer] = []
    @Published private(set) var requestingDevice: String?
    @Published private(set) var status: String?
    @Published private(set) var running = false
    @Published private(set) var connecting = false
    @Published private(set) var fraction: Double?
    var receive: ((URL) -> Void)?

    #if SYNC_TEST
    private static let service = "_grtest-\(ProcessInfo.processInfo.processIdentifier)._tcp"
    #else
    private static let service = "_gifrelay._tcp"
    #endif
    private let role: Role
    private var listener: NWListener?
    private var browser: NWBrowser?
    private var connection: NWConnection?
    private var links: Data?
    private var timeout: Task<Void, Never>?
    private var approved = false
    private var parameters: NWParameters {
        let options = NWParameters.tcp
        options.includePeerToPeer = true
        options.prohibitedInterfaceTypes = [.cellular]
        options.preferNoProxies = true
        return options
    }

    init(role: Role) { self.role = role }

    func start(archive: URL? = nil) {
        stop()
        running = true
        status = "Starting Wi-Fi sync…"
        switch role {
        case .sender:
            guard let archive else { stop(status: "Missing favorite links."); return }
            defer { try? FileManager.default.removeItem(at: archive) }
            do {
                let data = try Data(contentsOf: archive)
                guard (1...GIFLibrary.maxHeader).contains(data.count) else { throw LibraryError.invalidArchive }
                links = data
                let server = try NWListener(using: parameters)
                listener = server
                server.service = .init(name: nil, type: Self.service)
                server.stateUpdateHandler = { [weak self, weak server] state in
                    MainActor.assumeIsolated {
                        guard let self, let server, self.listener === server else { return }
                        switch state {
                        case .ready: self.status = "Waiting for your iPhone."
                        case .waiting(let error): self.waiting(error)
                        case .failed(let error): self.fail(error)
                        default: break
                        }
                    }
                }
                server.newConnectionHandler = { [weak self, weak server] client in
                    MainActor.assumeIsolated {
                        guard let self, let server, self.listener === server, self.connection == nil else {
                            client.cancel()
                            return
                        }
                        self.begin(client)
                    }
                }
                server.start(queue: .main)
            } catch { stop(status: error.localizedDescription) }
        case .receiver:
            let search = NWBrowser(for: .bonjour(type: Self.service, domain: nil), using: parameters)
            browser = search
            search.stateUpdateHandler = { [weak self, weak search] state in
                MainActor.assumeIsolated {
                    guard let self, let search, self.browser === search else { return }
                    switch state {
                    case .ready: self.status = "Looking for your computer over Wi-Fi…"
                    case .waiting(let error): self.waiting(error)
                    case .failed(let error): self.fail(error)
                    default: break
                    }
                }
            }
            search.browseResultsChangedHandler = { [weak self, weak search] results, _ in
                MainActor.assumeIsolated {
                    guard let self, let search, self.browser === search else { return }
                    self.peers = results.compactMap { result -> Peer? in
                        guard case let .service(name, _, _, _) = result.endpoint else { return nil }
                        return Peer(id: result.endpoint, name: name)
                    }.sorted { $0.name < $1.name }
                }
            }
            search.start(queue: .main)
        }
    }

    func connect(to peer: Peer) {
        guard browser != nil, connection == nil else { return }
        status = "Connecting to \(peer.name)…"
        let options = parameters
        if case let .service(_, _, _, interface) = peer.id { options.requiredInterface = interface }
        begin(NWConnection(to: peer.id, using: options))
    }

    private func begin(_ client: NWConnection) {
        connection = client
        connecting = true
        wait(seconds: 20)
        client.stateUpdateHandler = { [weak self, weak client] state in
            MainActor.assumeIsolated {
                guard let self, let client, self.connection === client else { return }
                switch state {
                case .ready:
                    if self.role == .sender {
                        self.readFrame(limit: 128) { self.requestApproval($0) }
                    } else {
                        self.browser?.cancel()
                        self.browser = nil
                        self.requestTransfer()
                    }
                case .failed(let error): self.fail(error)
                case .waiting(let error): self.waiting(error)
                default: break
                }
            }
        }
        client.start(queue: .main)
    }

    private func requestTransfer() {
        #if os(iOS)
        let device = UIDevice.current
        var name = device.name
        if name == device.model || name.isEmpty {
            var info = utsname()
            uname(&info)
            let model = withUnsafeBytes(of: info.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
            name = "\(device.model) (\(model))"
        }
        #else
        var name = Host.current().localizedName ?? "Mac"
        #endif
        while name.utf8.count > 128 { name.removeLast() }
        if name.isEmpty { name = "iPhone" }
        status = "Waiting for your computer to approve \(name)…"
        wait(seconds: 100)
        send(Data(name.utf8))
        readFrame(limit: GIFLibrary.maxHeader) { data in
            let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            do {
                guard let receive = self.receive else { throw LibraryError.storage }
                try data.write(to: file, options: .atomic)
                self.status = "Saving favorite links…"
                receive(file)
            } catch { self.finishReceiving(.failure(error)) }
        }
    }

    private func requestApproval(_ data: Data) {
        guard let name = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !name.isEmpty, name.rangeOfCharacter(from: .controlCharacters.union(.newlines)) == nil else {
            stop(status: "Invalid device name.")
            return
        }
        requestingDevice = name
        status = "Waiting for your approval."
        wait(seconds: 90)
        // A pending read also dismisses the prompt if the phone cancels.
        readFrame(limit: 1) { reply in
            guard self.approved else { self.stop(status: "Unexpected response."); return }
            self.stop(status: reply == Data([1]) ? "Favorite links saved on your iPhone."
                      : "Your iPhone couldn’t save the favorite links.")
        }
    }

    func approve() {
        guard requestingDevice != nil, let links, connection != nil else { return }
        approved = true
        requestingDevice = nil
        status = "Sending favorite links…"
        wait(seconds: 90)
        send(links) { self.status = "Waiting for your iPhone to save the favorite links…" }
    }

    func finishReceiving(_ result: Result<Int, Error>) {
        guard connection != nil else { return }
        let message: String
        let response: UInt8
        switch result {
        case .success(let count):
            message = "Saved \(count) favorite links on this iPhone."
            response = 1
        case .failure(let error):
            message = error.localizedDescription
            response = 2
        }
        status = message
        send(Data([response])) { self.stop(status: message) }
    }

    private func send(_ data: Data, completion: (() -> Void)? = nil) {
        guard let client = connection else { return }
        client.send(content: SyncFrame.encode(data), completion: .contentProcessed { [weak self, weak client] error in
            MainActor.assumeIsolated {
                guard let self, let client, self.connection === client else { return }
                if let error { self.fail(error) } else { completion?() }
            }
        })
    }

    private func readFrame(limit: Int, completion: @escaping (Data) -> Void) {
        read(count: 4) { header in
            guard let size = SyncFrame.length(header, limit: limit) else {
                self.stop(status: "Invalid Wi-Fi sync message.")
                return
            }
            self.read(count: size, completion: completion)
        }
    }

    private func read(count: Int, partial: Data = Data(), completion: @escaping (Data) -> Void) {
        guard let client = connection else { return }
        let remaining = count - partial.count
        client.receive(minimumIncompleteLength: min(65536, remaining), maximumLength: min(65536, remaining)) {
            [weak self, weak client] data, _, ended, error in
            MainActor.assumeIsolated {
                guard let self, let client, self.connection === client else { return }
                if let error { self.fail(error); return }
                guard let data, !data.isEmpty else { self.stop(status: "The other device closed sync."); return }
                var buffer = partial
                buffer.append(data)
                if buffer.count == count {
                    completion(buffer)
                } else if ended {
                    self.stop(status: "Wi-Fi transfer ended early.")
                } else {
                    if self.role == .receiver && count > 4 {
                        self.fraction = Double(buffer.count) / Double(count)
                    }
                    self.read(count: count, partial: buffer, completion: completion)
                }
            }
        }
    }

    private func waiting(_ error: NWError) {
        status = "Allow Local Network access in Settings and check Wi-Fi. \(error.localizedDescription)"
    }

    private func fail(_ error: NWError) {
        stop(status: "Wi-Fi sync failed. Check Local Network access. \(error.localizedDescription)")
    }

    private func wait(seconds: UInt64) {
        timeout?.cancel()
        timeout = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            self?.stop(status: "Wi-Fi sync timed out. Start sync again on both devices.")
        }
    }

    func stop(status: String? = nil) {
        timeout?.cancel()
        connection?.cancel()
        connection = nil
        browser?.cancel()
        browser = nil
        listener?.cancel()
        listener = nil
        peers = []
        links = nil
        requestingDevice = nil
        approved = false
        fraction = nil
        running = false
        connecting = false
        self.status = status
    }
}
