import Foundation

@main
@MainActor
struct WiFiSyncTest {
    static func main() async throws {
        let sender = WiFiSync(role: .sender)
        let receiver = WiFiSync(role: .receiver)
        let payload = Data(repeating: 42, count: GIFLibrary.maxHeader)
        func wait(_ condition: () -> Bool) async throws {
            for _ in 0..<300 {
                if condition() { return }
                try await Task.sleep(for: .milliseconds(50))
            }
            fatalError("Timed out: \(sender.status ?? "-") / \(receiver.status ?? "-")")
        }
        for approve in [false, true] {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try payload.write(to: url)
            var saved = false
            receiver.receive = { file in
                defer { try? FileManager.default.removeItem(at: file) }
                let received = try? Data(contentsOf: file)
                precondition(approve && received == payload)
                saved = true
                receiver.finishReceiving(.success(1))
            }
            sender.start(archive: url)
            receiver.start()
            try await wait { !receiver.peers.isEmpty }
            receiver.connect(to: receiver.peers[0])
            try await wait { sender.requestingDevice != nil }
            precondition(!saved)
            if approve { sender.approve() } else { sender.stop() }
            try await wait { !receiver.running && !sender.running }
            precondition(saved == approve)
            if approve { precondition(sender.status == "Favorite links saved on your iPhone.") }
            receiver.receive = nil
        }
        print("Bonjour discovery, rejection, approval, 2 MiB transfer and acknowledgement passed")
    }
}
