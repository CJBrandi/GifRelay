import AppKit

@main
struct RunningClientTest {
    @MainActor static func main() async throws {
        let clients = DiscordClient.running()
        precondition(clients.count == 1)
        let client = clients[0]
        precondition(client.id == "org.equicord.equibop")
        let desktop = DiscordDesktop()
        let selected = try desktop.client()
        precondition(selected.id == client.id)
        let rows = try await desktop.favorites()
        let urls = Set(rows.map(\.url))
        let sources = rows.filter { $0.src?.hasPrefix("https://") == true }
        precondition(!rows.isEmpty && urls.count == rows.count && sources.count == rows.count)
        print(client.id, urls.count, "unique favorites,", sources.count, "HTTPS sources")
    }
}
