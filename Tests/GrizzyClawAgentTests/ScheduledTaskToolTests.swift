import XCTest
import GrizzyClawCore
@testable import GrizzyClawAgent

final class ScheduledTaskToolTests: XCTestCase {
    func testCreateScheduledTaskWritesJsonAndAcceptsAliases() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let url = dir.appendingPathComponent("scheduled_tasks.json")
        let out = GrizzyClawInternalToolStubs.result(
            tool: "create_scheduled_task",
            arguments: [
                "title": "Morning check-in",
                "schedule": "0 9 * * *",
                "prompt": "Summarize overnight inbox",
                "workspace_id": "ws_other",
            ],
            workspaceId: "ws_test",
            config: UserConfigSnapshot.empty,
            scheduledTasksURL: url
        )

        XCTAssertTrue(out.contains("task_"))
        let tasks = try ScheduledTasksRepository.load(from: url)
        XCTAssertEqual(tasks.count, 1)
        XCTAssertEqual(tasks[0].name, "Morning check-in")
        XCTAssertEqual(tasks[0].cron, "0 9 * * *")
        XCTAssertEqual(tasks[0].message, "Summarize overnight inbox")
        XCTAssertEqual(tasks[0].workspaceId, "ws_other")
    }

    func testUpdateScheduledTaskMergesPartialFields() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("scheduled_tasks.json")

        let created = try ScheduledTasksRepository.create(
            name: "Security check",
            cron: "30 4 * * *",
            message: "Old instructions",
            to: url
        )

        let out = GrizzyClawInternalToolStubs.result(
            tool: "update_scheduled_task",
            arguments: [
                "task_id": created.taskId,
                "cron": "30 23 * * *",
                "message": "Run security audit; save to ~/Documents/Security.md",
            ],
            workspaceId: nil,
            config: UserConfigSnapshot.empty,
            scheduledTasksURL: url
        )

        XCTAssertTrue(out.contains(created.taskId))
        let tasks = try ScheduledTasksRepository.load(from: url)
        XCTAssertEqual(tasks[0].name, "Security check")
        XCTAssertEqual(tasks[0].cron, "30 23 * * *")
        XCTAssertEqual(tasks[0].message, "Run security audit; save to ~/Documents/Security.md")
    }

    func testRepositoryUpdateVisibleToListScheduledTasksTool() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("scheduled_tasks.json")

        let created = try ScheduledTasksRepository.create(
            name: "Check",
            cron: "0 9 * * *",
            message: "old message",
            to: url
        )
        _ = try ScheduledTasksRepository.update(
            taskId: created.taskId,
            name: "Check",
            cron: "0 9 * * *",
            message: "updated message",
            to: url
        )

        let out = GrizzyClawInternalToolStubs.result(
            tool: "list_scheduled_tasks",
            arguments: [:],
            workspaceId: nil,
            config: UserConfigSnapshot.empty,
            scheduledTasksURL: url
        )
        XCTAssertTrue(out.contains("updated message"))
        XCTAssertFalse(out.contains("old message"))
    }

    func testDeleteScheduledTaskRemovesFromJson() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("scheduled_tasks.json")

        let created = try ScheduledTasksRepository.create(
            name: "Temp task",
            cron: "0 9 * * *",
            message: "Do something",
            to: url
        )

        let out = GrizzyClawInternalToolStubs.result(
            tool: "delete_scheduled_task",
            arguments: ["task_id": created.taskId],
            workspaceId: nil,
            config: UserConfigSnapshot.empty,
            scheduledTasksURL: url
        )

        XCTAssertTrue(out.contains(created.taskId))
        XCTAssertTrue(out.contains("\"deleted\":true") || out.contains("\"deleted\": true"))
        let tasks = try ScheduledTasksRepository.load(from: url)
        XCTAssertTrue(tasks.isEmpty)
    }

    func testDeleteScheduledTaskNotFound() {
        let out = GrizzyClawInternalToolStubs.result(
            tool: "delete_scheduled_task",
            arguments: ["task_id": "task_missing"],
            workspaceId: nil,
            config: UserConfigSnapshot.empty,
            scheduledTasksURL: FileManager.default.temporaryDirectory
                .appendingPathComponent("missing-\(UUID().uuidString).json")
        )
        XCTAssertTrue(out.contains("not found") || out.contains("not_found"))
    }

    func testDeleteAllScheduledTasksClearsJson() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("scheduled_tasks.json")

        _ = try ScheduledTasksRepository.create(
            name: "A",
            cron: "0 9 * * *",
            message: "one",
            to: url
        )
        _ = try ScheduledTasksRepository.create(
            name: "B",
            cron: "0 10 * * *",
            message: "two",
            to: url
        )

        let out = GrizzyClawInternalToolStubs.result(
            tool: "delete_all_scheduled_tasks",
            arguments: [:],
            workspaceId: nil,
            config: UserConfigSnapshot.empty,
            scheduledTasksURL: url
        )

        XCTAssertTrue(out.contains("\"deleted_count\":2") || out.contains("\"deleted_count\": 2"))
        let tasks = try ScheduledTasksRepository.load(from: url)
        XCTAssertTrue(tasks.isEmpty)
    }

    func testRunScheduledTaskDefaultsToWaitModeOnMainThreadAvoidsDeadlock() {
        let out = GrizzyClawInternalToolStubs.result(
            tool: "run_scheduled_task",
            arguments: ["task_id": "task_deadbeef"],
            workspaceId: "ws_test",
            config: UserConfigSnapshot.empty
        )
        XCTAssertTrue(out.contains("task_deadbeef"))
        XCTAssertTrue(out.contains("deadlock_avoided"))
    }

    func testRunScheduledTaskAsyncWaitModeReturnsCompletedOrFailed() async {
        let out = await GrizzyClawInternalToolStubs.resultAsync(
            tool: "run_scheduled_task",
            arguments: ["task_id": "task_deadbeef", "wait": true],
            workspaceId: "ws_test",
            config: UserConfigSnapshot.empty
        )
        XCTAssertTrue(out.contains("task_deadbeef"))
        XCTAssertTrue(out.contains("run_failed") || out.contains("completed") || out.contains("not found"))
    }

    func testRunScheduledTaskFireAndForgetReturnsStarted() {
        let out = GrizzyClawInternalToolStubs.result(
            tool: "run_scheduled_task",
            arguments: ["task_id": "task_deadbeef", "wait": false],
            workspaceId: "ws_test",
            config: UserConfigSnapshot.empty
        )
        XCTAssertTrue(out.contains("task_deadbeef"))
        XCTAssertTrue(out.contains("started"))
    }

    func testRunScheduledTaskWaitModeOffMainThreadReturnsCompletedEnvelope() {
        let exp = expectation(description: "off-main")
        DispatchQueue.global(qos: .userInitiated).async {
            let out = GrizzyClawInternalToolStubs.result(
                tool: "run_scheduled_task",
                arguments: ["task_id": "task_missing", "wait": true],
                workspaceId: "ws_test",
                config: UserConfigSnapshot.empty
            )
            XCTAssertTrue(out.contains("run_failed") || out.contains("completed") || out.contains("not found"))
            exp.fulfill()
        }
        wait(for: [exp], timeout: 60)
    }

    func testCreateScheduledTaskRejectsInvalidCron() {
        let out = GrizzyClawInternalToolStubs.result(
            tool: "create_scheduled_task",
            arguments: [
                "name": "Bad cron",
                "cron": "not-a-cron",
                "message": "Do something",
            ],
            workspaceId: nil,
            config: UserConfigSnapshot.empty,
            scheduledTasksURL: FileManager.default.temporaryDirectory
                .appendingPathComponent("missing-\(UUID().uuidString).json")
        )
        XCTAssertTrue(out.contains("Invalid cron expression"))
    }

    func testAllowlistExcludesSchedulerToolsUnlessAssigned() {
        let discovery = MCPToolsDiscoveryResult(
            servers: ["demo": [MCPToolDescriptor(name: "ping", description: "Ping")]],
            errorMessage: nil
        )
        let filtered = discovery
            .mergingPythonInternalTools()
            .filteredByWorkspaceAllowlist([("demo", "ping")])

        XCTAssertNil(filtered.servers["grizzyclaw"])
        XCTAssertEqual(filtered.servers["demo"]?.map(\.name), ["ping"])
    }

    func testAllowlistIncludesSchedulerToolsWhenAssigned() {
        let discovery = MCPToolsDiscoveryResult(
            servers: ["demo": [MCPToolDescriptor(name: "ping", description: "Ping")]],
            errorMessage: nil
        )
        let filtered = discovery
            .mergingPythonInternalTools()
            .filteredByWorkspaceAllowlist([
                ("demo", "ping"),
                ("grizzyclaw", "create_scheduled_task"),
                ("grizzyclaw", "list_scheduled_tasks"),
            ])

        XCTAssertNotNil(filtered.servers["grizzyclaw"]?.first(where: { $0.name == "create_scheduled_task" }))
        XCTAssertNotNil(filtered.servers["grizzyclaw"]?.first(where: { $0.name == "delete_scheduled_task" }))
        XCTAssertEqual(filtered.servers["demo"]?.map(\.name), ["ping"])
    }

    func testAllowlistIncludesAllSchedulerToolsWhenAnySchedulerToolAssigned() {
        let discovery = MCPToolsDiscoveryResult(
            servers: ["demo": [MCPToolDescriptor(name: "ping", description: "Ping")]],
            errorMessage: nil
        )
        let filtered = discovery
            .mergingPythonInternalTools()
            .filteredByWorkspaceAllowlist([
                ("grizzyclaw", "list_scheduled_tasks"),
            ])

        XCTAssertNotNil(filtered.servers["grizzyclaw"]?.first(where: { $0.name == "delete_all_scheduled_tasks" }))
    }
}
