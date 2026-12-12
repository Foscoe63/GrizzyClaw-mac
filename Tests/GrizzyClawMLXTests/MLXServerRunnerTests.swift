import XCTest
import GrizzyClawCore
@testable import GrizzyClawMLX

final class MLXServerRunnerTests: XCTestCase {
    func testSharedRunnerServesAsInferenceDelegate() {
        let runner: any MLXInferenceServing = MLXServerRunner.shared
        GrizzyClawMLXServerEngine.setDelegate(runner)
        XCTAssertNotNil(GrizzyClawMLXServerEngine.delegate())
        GrizzyClawMLXServerEngine.setDelegate(nil)
        XCTAssertNil(GrizzyClawMLXServerEngine.delegate())
    }

    func testDeleteUnknownModelReturnsFalse() async throws {
        let deleted = try await MLXServerRunner().deleteModel(modelId: "grizzy-test/definitely-not-installed")
        XCTAssertFalse(deleted)
    }
}
