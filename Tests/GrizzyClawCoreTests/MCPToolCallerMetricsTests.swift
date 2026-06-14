import XCTest

@testable import GrizzyClawCore

@MainActor
final class MCPToolCallerMetricsTests: XCTestCase {
    override func tearDown() {
        MCPToolCallerMetrics.resetForTesting()
        super.tearDown()
    }

    func testFallbackRatio() {
        MCPToolCallerMetrics.resetForTesting()
        MCPToolCallerMetrics.recordNativeSuccess()
        MCPToolCallerMetrics.recordNativeSuccess()
        MCPToolCallerMetrics.recordPythonFallback(reason: "test")
        XCTAssertEqual(MCPToolCallerMetrics.nativeSuccessCount, 2)
        XCTAssertEqual(MCPToolCallerMetrics.pythonFallbackCount, 1)
        XCTAssertEqual(MCPToolCallerMetrics.fallbackRatio, 1.0 / 3.0, accuracy: 0.001)
    }
}
