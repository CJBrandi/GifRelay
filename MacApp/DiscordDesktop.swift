import AppKit
import Darwin
import Foundation

struct DiscordClient {
    let url: URL
    let executable: URL
    let id: String

    init?(_ url: URL) {
        guard let bundle = Bundle(url: url), let id = bundle.bundleIdentifier,
              let executable = bundle.executableURL,
              FileManager.default.isExecutableFile(atPath: executable.path),
              let frameworks = bundle.privateFrameworksURL,
              FileManager.default.fileExists(atPath: frameworks.appendingPathComponent("Electron Framework.framework").path)
        else { return nil }
        self.url = url
        self.executable = executable
        self.id = id
    }

    static func running() -> [Self] {
        let names = ["discord", "discordptb", "discordcanary", "discorddevelopment",
                     "equibop", "vesktop", "legcord", "armcord"]
        let urls = NSWorkspace.shared.runningApplications.compactMap { app -> URL? in
            guard app.activationPolicy == .regular, let url = app.bundleURL,
                  names.contains(url.deletingPathExtension().lastPathComponent.lowercased())
            else { return nil }
            return url
        }
        return Set(urls).compactMap(Self.init)
    }

    var profileName: String {
        if id == "com.hnc.Discord" { return "Discord Desktop" }
        return "Discord Desktop-" + id.replacingOccurrences(of: "/", with: "_")
    }

    func prepareProfile(at profile: URL) throws {
        let files = FileManager.default
        try files.createDirectory(at: profile, withIntermediateDirectories: true,
                                  attributes: [.posixPermissions: 0o700])
    }

    var dataVariable: String {
        switch id {
        case "dev.vencord.Vesktop": "VESKTOP_USER_DATA_DIR"
        default: "DISCORD_USER_DATA_DIR"
        }
    }
}

@MainActor
final class DiscordDesktop {
    private var pipe: DiscordFavoritesPipe?
    private let selectionKey = "DiscordClientURL"

    func select(_ url: URL?) {
        pipe = nil
        UserDefaults.standard.set(url, forKey: selectionKey)
    }

    func client() throws -> DiscordClient {
        if let url = UserDefaults.standard.url(forKey: selectionKey) {
            guard let client = DiscordClient(url) else { throw DiscordDesktopError.missing }
            return client
        }
        let clients = DiscordClient.running()
        guard clients.count == 1, let client = clients.first else { throw DiscordDesktopError.missing }
        return client
    }

    func favorites() async throws -> [DiscordExport.Favorite] {
        if pipe?.isRunning != true {
            let client = try client()
            if client.id == "org.equicord.equibop" {
                return try await Task.detached(priority: .userInitiated) {
                    try EquibopFavorites.read()
                }.value
            }
            let profile = try GIFLibrary.local().root.appendingPathComponent(client.profileName, isDirectory: true)
            if UserDefaults.standard.url(forKey: selectionKey) == nil {
                let alert = NSAlert()
                alert.messageText = "Use \(client.url.lastPathComponent) for Discord favorites?"
                alert.informativeText = "GifRelay will open \(client.url.path) with a separate profile. You can change this in the File menu."
                alert.addButton(withTitle: "Use App")
                alert.addButton(withTitle: "Cancel")
                guard alert.runModal() == .alertFirstButtonReturn else { throw CancellationError() }
                select(client.url)
            }
            try client.prepareProfile(at: profile)
            pipe = try DiscordFavoritesPipe(client: client, profile: profile)
        }
        guard let pipe else { throw DiscordDesktopError.connection }
        do {
            return try await pipe.favorites().sorted { ($0.order ?? 0) > ($1.order ?? 0) }
        } catch DiscordDesktopError.signIn {
            NSRunningApplication(processIdentifier: pipe.processID)?.activate()
            throw DiscordDesktopError.signIn
        } catch DiscordDesktopError.connection {
            self.pipe = nil
            throw DiscordDesktopError.connection
        }
    }
}

enum DiscordDesktopError: LocalizedError {
    case missing, cacheUnavailable, connection, signIn, favoritesUnavailable

    var errorDescription: String? {
        switch self {
        case .missing: "Open one Discord client or use File → Choose Discord App… to select an Electron app."
        case .cacheUnavailable: "Equibop’s saved favorites aren’t available. Check your signed-in profile and retry."
        case .connection: "Discord closed the connection. Try refreshing again."
        case .signIn: "Sign into the window GifRelay opened, then refresh again."
        case .favoritesUnavailable: "Discord’s favorites aren’t ready. Open GIFs → Favorites in Discord, then refresh again."
        }
    }
}

actor DiscordFavoritesPipe {
    nonisolated let processID: pid_t
    private let commands: CInt
    private let replies: CInt
    private var nextID = 0
    private var buffer = Data()
    private var ready = false

    nonisolated var isRunning: Bool { kill(processID, 0) == 0 }

    init(client: DiscordClient, profile: URL) throws {
        let executable = client.executable
        var toDiscord = [CInt](repeating: -1, count: 2)
        var fromDiscord = [CInt](repeating: -1, count: 2)
        guard pipe(&toDiscord) == 0 else { throw DiscordDesktopError.connection }
        var started = false
        defer {
            Darwin.close(toDiscord[0])
            if !started { Darwin.close(toDiscord[1]) }
        }
        guard pipe(&fromDiscord) == 0 else { throw DiscordDesktopError.connection }
        defer {
            Darwin.close(fromDiscord[1])
            if !started { Darwin.close(fromDiscord[0]) }
        }
        let readEnd = fcntl(toDiscord[0], F_DUPFD_CLOEXEC, 10)
        let writeEnd = fcntl(fromDiscord[1], F_DUPFD_CLOEXEC, 10)
        defer {
            if readEnd >= 0 { Darwin.close(readEnd) }
            if writeEnd >= 0 { Darwin.close(writeEnd) }
        }
        guard readEnd >= 0, writeEnd >= 0,
              fcntl(toDiscord[1], F_SETFD, FD_CLOEXEC) == 0,
              fcntl(fromDiscord[0], F_SETFD, FD_CLOEXEC) == 0,
              fcntl(toDiscord[1], F_SETNOSIGPIPE, 1) == 0 else { throw DiscordDesktopError.connection }

        var actions: posix_spawn_file_actions_t?
        guard posix_spawn_file_actions_init(&actions) == 0 else { throw DiscordDesktopError.connection }
        defer { posix_spawn_file_actions_destroy(&actions) }
        var attributes: posix_spawnattr_t?
        guard posix_spawnattr_init(&attributes) == 0 else { throw DiscordDesktopError.connection }
        defer { posix_spawnattr_destroy(&attributes) }
        // The two inherited pipe ends are the only DevTools transport.
        guard posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_CLOEXEC_DEFAULT)) == 0,
              posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0) == 0,
              posix_spawn_file_actions_addopen(&actions, 1, "/dev/null", O_WRONLY, 0) == 0,
              posix_spawn_file_actions_addopen(&actions, 2, "/dev/null", O_WRONLY, 0) == 0,
              posix_spawn_file_actions_adddup2(&actions, readEnd, 3) == 0,
              posix_spawn_file_actions_adddup2(&actions, writeEnd, 4) == 0 else {
            throw DiscordDesktopError.connection
        }

        var argv = [
            executable.path, "--remote-debugging-pipe", "--multi-instance", "--user-data-dir=" + profile.path
        ].map { strdup($0) }
        var variables = ProcessInfo.processInfo.environment
        variables[client.dataVariable] = profile.path
        var environment = variables.map { strdup("\($0.key)=\($0.value)") }
        defer {
            argv.forEach { free($0) }
            environment.forEach { free($0) }
        }
        guard argv.allSatisfy({ $0 != nil }), environment.allSatisfy({ $0 != nil }) else {
            throw DiscordDesktopError.connection
        }
        argv.append(nil)
        environment.append(nil)
        var child: pid_t = 0
        let error = executable.path.withCString { path in
            argv.withUnsafeMutableBufferPointer { args in
                environment.withUnsafeMutableBufferPointer { env in
                    posix_spawn(&child, path, &actions, &attributes, args.baseAddress!, env.baseAddress!)
                }
            }
        }
        guard error == 0 else { throw DiscordDesktopError.connection }
        started = true
        commands = toDiscord[1]
        replies = fromDiscord[0]
        processID = child
        let pid = child
        DispatchQueue.global(qos: .utility).async {
            while waitpid(pid, nil, 0) == -1 && errno == EINTR {}
        }
    }

    deinit {
        Darwin.close(commands)
        Darwin.close(replies)
    }

    func favorites() async throws -> [DiscordExport.Favorite] {
        if !ready {
            let version = try command("Browser.getVersion", seconds: 120)
            guard version["product"] is String else { throw DiscordDesktopError.connection }
            ready = true
        }
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(45)
        while clock.now < deadline {
            try Task.checkCancellation()
            if let favorites = try readFavorites() { return favorites }
            try await Task.sleep(for: .milliseconds(750))
        }
        throw DiscordDesktopError.favoritesUnavailable
    }

    private func readFavorites() throws -> [DiscordExport.Favorite]? {
        let result = try command("Target.getTargets")
        let targets = result["targetInfos"] as? [[String: Any]] ?? []
        let discordPages = targets.compactMap { target -> (URL, String)? in
            guard target["type"] as? String == "page", let address = target["url"] as? String,
                  let url = URL(string: address), url.scheme == "https", ["discord.com", "ptb.discord.com", "canary.discord.com"].contains(url.host),
                  url.port == nil || url.port == 443,
                  let id = target["targetId"] as? String else { return nil }
            return (url, id)
        }
        guard let app = discordPages.first(where: { $0.0.path.hasPrefix("/channels/") }) else {
            if discordPages.contains(where: { $0.0.path == "/login" }) { throw DiscordDesktopError.signIn }
            return nil
        }
        let attached = try command("Target.attachToTarget", params: ["targetId": app.1, "flatten": true])
        guard let session = attached["sessionId"] as? String else { return nil }
        defer { _ = try? command("Target.detachFromTarget", params: ["sessionId": session], seconds: 2) }
        let evaluation = try command("Runtime.evaluate", params: [
            "expression": Self.favoritesExpression, "awaitPromise": true, "returnByValue": true,
            "timeout": 10_000
        ], session: session, seconds: 12)
        guard let result = evaluation["result"] as? [String: Any],
              let rows = result["value"] as? [[String: Any]], !rows.isEmpty else { return nil }
        guard rows.count <= GIFLibrary.maxEntries else { throw ImportError.libraryFull }
        let bytes = try JSONSerialization.data(withJSONObject: rows)
        return try JSONDecoder().decode([DiscordExport.Favorite].self, from: bytes)
    }

    private func command(_ method: String, params: [String: Any] = [:],
                         session: String? = nil, seconds: Int = 6) throws -> [String: Any] {
        nextID += 1
        let id = nextID
        var message: [String: Any] = ["id": id, "method": method, "params": params]
        if let session { message["sessionId"] = session }
        var bytes = try JSONSerialization.data(withJSONObject: message)
        bytes.append(0)
        // Each command is much smaller than a pipe buffer and only one is in flight.
        try bytes.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { throw DiscordDesktopError.connection }
            var offset = 0
            while offset < raw.count {
                let sent = Darwin.write(commands, base.advanced(by: offset), raw.count - offset)
                if sent == -1 && errno == EINTR { continue }
                guard sent > 0 else { throw DiscordDesktopError.connection }
                offset += sent
            }
        }

        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(seconds)
        while clock.now < deadline {
            while let end = buffer.firstIndex(of: 0) {
                let packet = Data(buffer[..<end])
                buffer.removeSubrange(...end)
                guard let reply = try JSONSerialization.jsonObject(with: packet) as? [String: Any],
                      reply["id"] as? Int == id else { continue }
                return reply["result"] as? [String: Any] ?? [:]
            }

            var descriptor = pollfd(fd: replies, events: Int16(POLLIN), revents: 0)
            let delay = deadline - clock.now
            let parts = delay.components
            let millis = Int32(max(1, parts.seconds * 1_000 + parts.attoseconds / 1_000_000_000_000_000))
            let ready = poll(&descriptor, 1, millis)
            if ready == -1 && errno == EINTR { continue }
            guard ready > 0 else { throw DiscordDesktopError.connection }
            var chunk = [UInt8](repeating: 0, count: 32 * 1024)
            let count = Darwin.read(replies, &chunk, chunk.count)
            if count == -1 && errno == EINTR { continue }
            guard count > 0, buffer.count + count <= 2 * GIFLibrary.maxHeader else {
                throw DiscordDesktopError.connection
            }
            buffer.append(contentsOf: chunk.prefix(count))
        }
        throw DiscordDesktopError.connection
    }

    private static let favoritesExpression = #"""
    (async () => {
        if (!["https://discord.com", "https://ptb.discord.com", "https://canary.discord.com"].includes(location.origin) ||
            !location.pathname.startsWith("/channels/")) return null;

        function favorites(settings) {
            const gifs = settings?.favoriteGifs?.gifs;
            if (!gifs || typeof gifs !== "object" || Array.isArray(gifs)) return null;
            const rows = Object.entries(gifs);
            if (!rows.length || rows.some(([url, gif]) => !url || !gif || typeof gif !== "object")) return null;
            // Equicord also stores non-GIF favorites with format zero.
            return rows.filter(([, gif]) => gif.format !== 0)
                .map(([url, gif]) => ({url, src: gif.src, order: gif.order}));
        }

        const common = globalThis.Vencord?.Webpack?.Common;
        if (common?.UserSettingsProtoStore) {
            try {
                await common.UserSettingsActionCreators?.FrecencyUserSettingsActionCreators?.loadIfNecessary?.();
                const rows = favorites(common.UserSettingsProtoStore.frecencyWithoutFetchingLatest);
                if (rows) return rows;
            } catch { /* Fall back to the Discord settings module. */ }
        }
        const chunks = globalThis.webpackChunkdiscord_app;
        if (!chunks) return null;
        let loader;
        chunks.push([[Symbol("GifRelay")], {}, require => { loader = require; }]);
        chunks.pop();
        if (!loader?.c) return null;
        for (const module of Object.values(loader.c)) {
            const exports = module?.exports;
            if (!exports || exports === globalThis) continue;
            let candidates;
            try { candidates = [exports, ...Object.values(exports)]; }
            catch { candidates = [exports]; }
            for (const candidate of candidates) {
                try {
                    if (!candidate?.ProtoClass?.typeName?.endsWith(".FrecencyUserSettings") ||
                        typeof candidate.getCurrentValue !== "function") continue;
                    if (typeof candidate.loadIfNecessary === "function") await candidate.loadIfNecessary();
                    const rows = favorites(candidate.getCurrentValue());
                    if (rows) return rows;
                } catch { /* Discord may still be loading its settings. */ }
            }
        }
        return null;
    })()
    """#
}
