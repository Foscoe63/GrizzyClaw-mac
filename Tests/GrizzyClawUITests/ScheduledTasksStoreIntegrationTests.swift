import Combine
import XCTest
import GrizzyClawCore
@testable import GrizzyClawAgent
@testable import GrizzyClawCore
@testable import GrizzyClawUI

@MainActor
final class ScheduledTasksStoreIntegrationTests: XCTestCase {
    override func tearDown() {
        ScheduledTasksPersistence.testingTasksURL = nil
        super.tearDown()
    }

    func testMCPCreateTaskAppearsInStoreWithoutManualReload() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("scheduled_tasks.json")
        ScheduledTasksPersistence.testingTasksURL = url

        let store = ScheduledTasksStore()
        XCTAssertTrue(store.tasks.isEmpty)

        let storeUpdated = expectation(description: "store reflects MCP create")
        var subscription: AnyCancellable?
        subscription = store.$tasks
            .receive(on: DispatchQueue.main)
            .sink { tasks in
                guard tasks.count == 1 else { return }
                storeUpdated.fulfill()
                subscription?.cancel()
            }

        let out = GrizzyClawInternalToolStubs.result(
            tool: "create_scheduled_task",
            arguments: [
                "name": "Nightly Security Check",
                "cron": "30 23 * * *",
                "message": "Audit the system",
            ],
            workspaceId: "default",
            config: UserConfigSnapshot.empty,
            scheduledTasksURL: url
        )
        XCTAssertTrue(out.contains("\"ok\":true"), out)

        wait(for: [storeUpdated], timeout: 2.0)

        XCTAssertEqual(store.tasks.count, 1)
        XCTAssertEqual(store.tasks[0].name, "Nightly Security Check")
        XCTAssertEqual(store.tasks[0].cron, "30 23 * * *")
    }

    func testUIEditVisibleToListScheduledTasksTool() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("scheduled_tasks.json")
        ScheduledTasksPersistence.testingTasksURL = url

        let store = ScheduledTasksStore()
        let created = try store.createTask(
            name: "Check",
            cron: "0 9 * * *",
            message: "old message",
            mcpPostAction: nil
        )
        XCTAssertEqual(created.name, "Check")
        let taskId = created.taskId
        XCTAssertEqual(store.tasks[0].taskId, taskId)

        try store.updateTask(
            taskId: taskId,
            name: "Check",
            cron: "0 9 * * *",
            message: "updated from UI",
            mcpPostAction: nil
        )

        let out = GrizzyClawInternalToolStubs.result(
            tool: "list_scheduled_tasks",
            arguments: [:],
            workspaceId: nil,
            config: UserConfigSnapshot.empty,
            scheduledTasksURL: url
        )
        XCTAssertTrue(out.contains("updated from UI"), out)
        XCTAssertFalse(out.contains("old message"))
    }
}
