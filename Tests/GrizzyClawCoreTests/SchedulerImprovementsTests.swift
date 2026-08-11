import XCTest
@testable import GrizzyClawCore

final class SchedulerImprovementsTests: XCTestCase {
    func testAsyncTimeoutThrowsWhenExceeded() async {
        do {
            _ = try await GrizzyAsyncTimeout.run(
                seconds: 1,
                timeoutError: GrizzyAsyncTimeout.GrizzyAsyncTimeoutError.timedOut(seconds: 1)
            ) {
                try await Task.sleep(nanoseconds: 2_000_000_000)
                return "slow"
            }
            XCTFail("Expected timeout")
        } catch let err as GrizzyAsyncTimeout.GrizzyAsyncTimeoutError {
            if case .timedOut(let seconds) = err {
                XCTAssertEqual(seconds, 1)
            } else {
                XCTFail("Wrong GrizzyAsyncTimeoutError case")
            }
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testDisabledTasksPersistenceRoundTrip() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("disabled-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }

        try ScheduledTasksDisabledPersistence.save(["task_a", "task_b"], to: url)
        let loaded = ScheduledTasksDisabledPersistence.load(from: url)
        XCTAssertEqual(loaded, Set(["task_a", "task_b"]))
    }

    func testScheduledTaskRecordWorkspaceIdRoundTrip() throws {
        let json = """
        {"task_id":"t1","name":"N","cron":"* * * * *","message":"M","workspace_id":"ws_a"}
        """.data(using: .utf8)!
        let task = try JSONDecoder().decode(ScheduledTaskRecord.self, from: json)
        XCTAssertEqual(task.workspaceId, "ws_a")
        let encoded = try JSONEncoder().encode(task)
        let decoded = try JSONDecoder().decode(ScheduledTaskRecord.self, from: encoded)
        XCTAssertEqual(decoded.workspaceId, "ws_a")
    }

    func testFolderWatcherGlobMatching() {
        XCTAssertTrue(
            FolderWatcherGlobMatching.matches(
                relativePath: "foo/bar.txt",
                includeGlobs: ["**/*.txt"],
                excludeGlobs: []
            )
        )
        XCTAssertFalse(
            FolderWatcherGlobMatching.matches(
                relativePath: "foo/bar.md",
                includeGlobs: ["**/*.txt"],
                excludeGlobs: []
            )
        )
    }

    func testFolderWatcherChangedPathGlobFilter() {
        let root = "/tmp/watch"
        XCTAssertTrue(
            FolderWatcherGlobMatching.anyChangedPathMatches(
                changedPaths: ["/tmp/watch/docs/readme.txt"],
                watchRoot: root,
                includeGlobs: ["**/*.txt"],
                excludeGlobs: []
            )
        )
        XCTAssertFalse(
            FolderWatcherGlobMatching.anyChangedPathMatches(
                changedPaths: ["/tmp/watch/docs/readme.md"],
                watchRoot: root,
                includeGlobs: ["**/*.txt"],
                excludeGlobs: []
            )
        )
    }

    func testFolderWatcherPromptIncludesWatchPath() {
        let watcher = FolderWatcherRecord(
            id: "w1",
            name: "Downloads",
            instructions: "Organize by type.",
            watchPath: "/Volumes/Storage/Downloads",
            recursive: true,
            responsiveness: "balanced",
            enabled: true,
            includeGlobs: [],
            excludeGlobs: [],
            maxConvergence: 5,
            optionalLlmModel: nil,
            workspaceId: "default",
            createdAt: "2026-01-01T00:00:00Z",
            lastTriggeredAt: nil,
            lastError: nil
        )
        let manual = FolderWatcherPromptBuilder.userMessage(
            watcher: watcher,
            changedPaths: [],
            manual: true
        )
        XCTAssertTrue(manual.contains("Watch path: /Volumes/Storage/Downloads"))
        XCTAssertTrue(manual.contains("manual run once"))
        XCTAssertTrue(manual.contains("Organize by type."))

        let fs = FolderWatcherPromptBuilder.userMessage(
            watcher: watcher,
            changedPaths: ["/Volumes/Storage/Downloads/a.pdf"],
            manual: false
        )
        XCTAssertTrue(fs.contains("- /Volumes/Storage/Downloads/a.pdf"))
        XCTAssertTrue(fs.contains("Changed paths:"))
    }

    func testMCPValueConversionNSNumberInt() throws {
        let values = try GrizzyMCPValueConversion.mcpValues(from: ["count": NSNumber(value: 42)])
        guard case .int(42) = values["count"] else {
            return XCTFail("Expected int 42, got \(String(describing: values["count"]))")
        }
    }

    func testScheduledTaskServiceTimeoutClearsInFlightAndRecordsHistory() async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("sched-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer {
            ScheduledTasksPersistence.testingTasksURL = nil
            try? FileManager.default.removeItem(at: tmp)
        }

        let tasksURL = tmp.appendingPathComponent("scheduled_tasks.json")
        let task = ScheduledTaskRecord(
            taskId: "task_timeout_test",
            userId: "gui_user",
            name: "Timeout test",
            cron: "* * * * *",
            message: "hello",
            mcpPostAction: nil,
            workspaceId: "ws_test"
        )
        try ScheduledTasksPersistence.save([task], to: tasksURL)
        ScheduledTasksPersistence.testingTasksURL = tasksURL

        ScheduledTaskSchedulerOwnership.claim()
        defer { ScheduledTaskSchedulerOwnership.release() }

        let slowRunner = SlowScheduledTaskRunner(delayNanoseconds: 3_000_000_000)
        let service = GrizzyClawScheduledTaskService.shared
        await service.setRunner(slowRunner)
        await service.setRunTimeoutOverrideForTesting(1)

        var recorded: ScheduledRunRecord?
        let obs = NotificationCenter.default.addObserver(
            forName: .grizzyClawScheduledTaskDidRun,
            object: nil,
            queue: nil
        ) { note in
            guard let taskId = note.userInfo?["task_id"] as? String, taskId == task.taskId else { return }
            recorded = ScheduledRunHistory.lastRun(forTaskId: taskId)
        }
        defer { NotificationCenter.default.removeObserver(obs) }

        do {
            _ = try await service.runTaskNow(taskId: task.taskId)
            XCTFail("Expected timeout")
        } catch let err as GrizzyClawScheduledTaskError {
            if case .timedOut(let seconds) = err {
                XCTAssertEqual(seconds, 1)
            } else {
                XCTFail("Wrong error: \(err)")
            }
        }

        let inFlight = await ScheduledTaskRuntimeState.shared.isInFlight(taskId: task.taskId)
        XCTAssertFalse(inFlight, "Timeout should clear in-flight guard")

        let canRunAgain = await ScheduledTaskRuntimeState.shared.beginRun(taskId: task.taskId)
        XCTAssertTrue(canRunAgain, "Task should be runnable again after timeout")
        await ScheduledTaskRuntimeState.shared.endRun(taskId: task.taskId)

        let last = recorded ?? ScheduledRunHistory.lastRun(forTaskId: task.taskId)
        XCTAssertEqual(last?.status, "timeout")
        XCTAssertEqual(last?.taskId, task.taskId)

        await service.setRunTimeoutOverrideForTesting(nil)
        await service.setRunner(nil)
    }
}

private struct SlowScheduledTaskRunner: ScheduledTaskRunning, Sendable {
    let delayNanoseconds: UInt64

    @MainActor
    func runScheduledTask(_ task: ScheduledTaskRecord, workspaceId: String) async throws -> String {
        try await Task.sleep(nanoseconds: delayNanoseconds)
        return "slow result"
    }
}
