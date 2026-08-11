import CoreServices
import Foundation

/// Native folder watcher runtime (FSEvents + debounce + globs).
public actor GrizzyClawFolderWatcherService {
    public static let shared = GrizzyClawFolderWatcherService()

    private var runner: (any FolderWatcherRunning)?
    private var reloadTask: Task<Void, Never>?
    private var streams: [String: FSEventStreamRef] = [:]
    private var pendingTimers: [String: Task<Void, Never>] = [:]
    private var convergenceCounts: [String: Int] = [:]
    /// Accumulated FSEvent paths between debounce/convergence cycles (cleared when a run starts).
    private var pendingChangedPaths: [String: [String]] = [:]

    private init() {}

    public func setRunner(_ runner: (any FolderWatcherRunning)?) {
        self.runner = runner
    }

    public func start() {
        guard reloadTask == nil else { return }
        reloadTask = Task { await self.reloadLoop() }
        GrizzyClawLog.info("native folder watcher service started")
    }

    public func stop() {
        reloadTask?.cancel()
        reloadTask = nil
        stopAllStreams()
    }

    public func runWatcherNow(id: String) async throws -> String {
        let watchers = try WatchersPersistence.loadAll()
        guard let watcher = watchers.first(where: { $0.id == id }) else {
            throw NSError(domain: "GrizzyClawFolderWatcher", code: 404, userInfo: [NSLocalizedDescriptionKey: "Watcher not found"])
        }
        return try await executeWatcher(watcher, manual: true)
    }

    private func reloadLoop() async {
        while !Task.isCancelled {
            do {
                try await reloadWatchers()
            } catch {
                GrizzyClawLog.error("folder watcher reload failed: \(error.localizedDescription)")
            }
            try? await Task.sleep(nanoseconds: 30_000_000_000)
        }
    }

    private func reloadWatchers() async throws {
        stopAllStreams()
        let watchers = try WatchersPersistence.loadAll().filter(\.enabled)
        for watcher in watchers {
            let path = (watcher.watchPath as NSString).expandingTildeInPath
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue else { continue }
            startStream(for: watcher, path: path)
        }
    }

    private func stopAllStreams() {
        for (_, stream) in streams {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
        }
        streams.removeAll()
        for (_, t) in pendingTimers { t.cancel() }
        pendingTimers.removeAll()
        convergenceCounts.removeAll()
        pendingChangedPaths.removeAll()
    }

    private func startStream(for watcher: FolderWatcherRecord, path: String) {
        let id = watcher.id
        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passRetained(WatcherCallbackBox(watcherId: id)).toOpaque(),
            retain: nil,
            release: { info in
                Unmanaged<WatcherCallbackBox>.fromOpaque(info!).release()
            },
            copyDescription: nil
        )
        let paths = [path] as CFArray
        var flags: FSEventStreamCreateFlags = FSEventStreamCreateFlags(
            kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes
        )
        if watcher.recursive {
            flags |= FSEventStreamCreateFlags(kFSEventStreamCreateFlagWatchRoot)
        }
        guard let stream = FSEventStreamCreate(
            nil,
            grizzyFolderWatcherCallback,
            &context,
            paths,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            0.25,
            flags
        ) else { return }
        FSEventStreamSetDispatchQueue(stream, DispatchQueue.global(qos: .utility))
        FSEventStreamStart(stream)
        streams[id] = stream
    }

    fileprivate func handleFSEvent(watcherId: String, changedPaths: [String]) {
        guard let watcher = try? WatchersPersistence.loadAll().first(where: { $0.id == watcherId }) else { return }
        let root = (watcher.watchPath as NSString).expandingTildeInPath
        guard FolderWatcherGlobMatching.anyChangedPathMatches(
            changedPaths: changedPaths,
            watchRoot: root,
            includeGlobs: watcher.includeGlobs,
            excludeGlobs: watcher.excludeGlobs
        ) else {
            return
        }

        var accumulated = pendingChangedPaths[watcherId] ?? []
        accumulated.append(contentsOf: changedPaths)
        pendingChangedPaths[watcherId] = Self.dedupePreservingOrder(accumulated)

        pendingTimers[watcherId]?.cancel()
        pendingTimers[watcherId] = Task {
            let delay = FolderWatcherGlobMatching.debounceSeconds(for: watcher.responsiveness)
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            await self.scheduleConvergenceCheck(watcher: watcher)
        }
    }

    private func scheduleConvergenceCheck(watcher: FolderWatcherRecord) async {
        let id = watcher.id
        let count = (convergenceCounts[id] ?? 0) + 1
        convergenceCounts[id] = count
        if count < max(1, watcher.maxConvergence) {
            pendingTimers[id] = Task {
                let delay = FolderWatcherGlobMatching.debounceSeconds(for: watcher.responsiveness)
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                await self.scheduleConvergenceCheck(watcher: watcher)
            }
            return
        }
        convergenceCounts[id] = 0
        let paths = pendingChangedPaths.removeValue(forKey: id) ?? []
        do {
            _ = try await executeWatcher(watcher, manual: false, changedPaths: paths)
        } catch {
            GrizzyClawLog.error("folder watcher \(id) failed: \(error.localizedDescription)")
        }
    }

    private func executeWatcher(
        _ watcher: FolderWatcherRecord,
        manual: Bool,
        changedPaths: [String] = []
    ) async throws -> String {
        guard let runner else {
            throw NSError(domain: "GrizzyClawFolderWatcher", code: 1, userInfo: [NSLocalizedDescriptionKey: "Watcher runner not registered"])
        }
        guard let workspaceId = resolveWorkspaceId(for: watcher) else {
            throw NSError(domain: "GrizzyClawFolderWatcher", code: 2, userInfo: [NSLocalizedDescriptionKey: "No workspace configured"])
        }
        let label = manual ? "MANUAL" : "FS"
        GrizzyClawSwarmActivityStore.appendLine("[watcher:\(label)] \(watcher.name) (\(watcher.id)) @ \(workspaceId)")
        do {
            let result = try await runner.runWatcher(watcher, workspaceId: workspaceId, changedPaths: changedPaths)
            var updated = watcher
            updated.lastTriggeredAt = isoNow()
            updated.lastError = nil
            try? WatchersPersistence.save(updated)
            GrizzyClawSwarmActivityStore.appendLine("[watcher:\(label)] done \(watcher.id): \(String(result.prefix(120)))")
            return result
        } catch {
            var updated = watcher
            updated.lastError = error.localizedDescription
            try? WatchersPersistence.save(updated)
            throw error
        }
    }

    private static func dedupePreservingOrder(_ items: [String]) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for item in items where seen.insert(item).inserted {
            out.append(item)
        }
        return out
    }

    private func resolveWorkspaceId(for watcher: FolderWatcherRecord) -> String? {
        if let wid = watcher.workspaceId?.trimmingCharacters(in: .whitespacesAndNewlines), !wid.isEmpty {
            return wid
        }
        guard let index = try? WorkspaceIndexLoader.load(from: GrizzyClawPaths.workspacesJSON) else { return nil }
        return index.activeWorkspaceId ?? index.workspaces.first?.id
    }

    private func isoNow() -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f.string(from: Date())
    }
}

private final class WatcherCallbackBox: @unchecked Sendable {
    let watcherId: String
    init(watcherId: String) {
        self.watcherId = watcherId
    }
}

private func grizzyFolderWatcherCallback(
    streamRef: ConstFSEventStreamRef,
    clientCallBackInfo: UnsafeMutableRawPointer?,
    numEvents: Int,
    eventPaths: UnsafeMutableRawPointer,
    eventFlags: UnsafePointer<FSEventStreamEventFlags>,
    eventIds: UnsafePointer<FSEventStreamEventId>
) {
    guard let info = clientCallBackInfo else { return }
    let box = Unmanaged<WatcherCallbackBox>.fromOpaque(info).takeUnretainedValue()
    let pathsArray = unsafeBitCast(eventPaths, to: NSArray.self) as? [String] ?? []
    Task {
        await GrizzyClawFolderWatcherService.shared.handleFSEvent(
            watcherId: box.watcherId,
            changedPaths: pathsArray
        )
    }
}
