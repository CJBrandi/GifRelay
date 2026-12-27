import BackgroundTasks
import UIKit

@MainActor
final class SyncDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        BackgroundSync.shared.register()
        return true
    }
}

@MainActor
final class BackgroundSync: ObservableObject {
    static let shared = BackgroundSync()
    private let resumeID = Bundle.main.bundleIdentifier! + ".resume"
    private let syncID = Bundle.main.bundleIdentifier! + ".sync.favorites"
    private let scheduler = BGTaskScheduler.shared
    private var worker: Task<Void, Never>?
    private var execution: BGTask?
    private var grace = UIBackgroundTaskIdentifier.invalid
    private var total = 0
    private var completed = 0
    @Published private(set) var running = false
    @Published var status: String?
    @Published var installing = false

    func register() {
        register(resumeID)
        if #available(iOS 26, *) { register(syncID) }
    }

    private func register(_ identifier: String) {
        scheduler.register(forTaskWithIdentifier: identifier, using: .main) { task in
            MainActor.assumeIsolated {
                if task.identifier == self.resumeID && self.running { self.scheduleResume() }
                if self.installing || self.execution != nil {
                    task.setTaskCompleted(success: false)
                } else if self.running {
                    // The process may have been suspended with a download still in flight.
                    self.attach(task)
                } else {
                    self.resumeIfNeeded(task)
                }
            }
        }
    }

    private func attach(_ task: BGTask) {
        execution = task
        task.expirationHandler = { [weak task] in
            Task { @MainActor in
                guard let task, self.execution === task else { return }
                self.worker?.cancel()
                self.execution = nil
                task.setTaskCompleted(success: false)
            }
        }
        reportProgress()
        endGrace()
    }

    private func reportProgress() {
        if #available(iOS 26, *), let task = execution as? BGContinuedProcessingTask {
            task.progress.totalUnitCount = Int64(total)
            task.progress.completedUnitCount = Int64(completed)
        }
    }

    private func scheduleResume() {
        let request = BGProcessingTaskRequest(identifier: resumeID)
        request.requiresNetworkConnectivity = true
        // iOS can decline background work. The checkpoint also survives a normal launch.
        try? scheduler.submit(request)
    }

    func resumeIfNeeded(_ task: BGTask? = nil) {
        guard !running, !installing, let library = try? GIFLibrary.local(),
              FileManager.default.fileExists(atPath: library.checkpointURL.path) else {
            task?.setTaskCompleted(success: true)
            return
        }
        do {
            let links = try DiscordExport.read(library.favoritesURL)
            let point = try JSONDecoder().decode(SyncCheckpoint.self, from: Data(contentsOf: library.checkpointURL))
            guard links.indices.contains(point.next), (0...point.next).contains(point.failed),
                  (0...point.failed).contains(point.expired ?? 0) else {
                throw ImportError.invalidExport
            }
            run(library, links, point, task)
        } catch {
            status = error.localizedDescription
            task?.setTaskCompleted(success: false)
        }
    }

    func start(_ library: GIFLibrary, links: [DiscordExport.Favorite]) throws {
        guard !running, !installing else { throw LibraryError.storage }
        try library.saveCheckpoint(SyncCheckpoint())
        run(library, links, SyncCheckpoint(), nil)
    }

    private func run(_ library: GIFLibrary, _ links: [DiscordExport.Favorite],
                     _ point: SyncCheckpoint, _ task: BGTask?) {
        running = true
        status = "Preparing downloads…"
        total = links.count
        completed = point.next
        scheduleResume()
        if let task {
            attach(task)
        } else {
            grace = UIApplication.shared.beginBackgroundTask(withName: "Save favorites") {
                self.endGrace()
            }
            if #available(iOS 26, *) {
                let request = BGContinuedProcessingTaskRequest(identifier: syncID, title: "Syncing GIFs",
                                                               subtitle: "Saving favorites for Messages")
                request.strategy = .queue
                try? scheduler.submit(request)
            }
        }

        worker = Task {
            var success = false
            var pending = true
            do {
                let (failed, expired) = try await library.syncFavorites(links, resume: point, checkpoint: library.saveCheckpoint) { current in
                    await MainActor.run {
                        self.completed = current - 1
                        self.reportProgress()
                        self.status = "Processing favorite \(current) of \(links.count)…"
                    }
                }
                try FileManager.default.removeItem(at: library.checkpointURL)
                completed = total
                reportProgress()
                pending = false
                success = true
                status = "\(total - failed) favorites available offline."
                if expired > 0 {
                    status? += " \(expired) Discord links expired. Refresh from Discord on your computer, then sync again."
                }
                if failed > expired { status? += " \(failed - expired) unavailable." }
            } catch is CancellationError {
                status = "Sync paused. Progress saved."
            } catch is URLError {
                status = "Connection interrupted. Progress saved."
            } catch {
                status = error.localizedDescription
                try? FileManager.default.removeItem(at: library.checkpointURL)
                pending = false
            }
            if !pending {
                scheduler.cancel(taskRequestWithIdentifier: resumeID)
                if #available(iOS 26, *), execution?.identifier != syncID {
                    scheduler.cancel(taskRequestWithIdentifier: syncID)
                }
            }
            execution?.setTaskCompleted(success: success)
            execution = nil
            endGrace()
            worker = nil
            running = false
        }
    }

    private func endGrace() {
        guard grace != .invalid else { return }
        UIApplication.shared.endBackgroundTask(grace)
        grace = .invalid
    }
}
