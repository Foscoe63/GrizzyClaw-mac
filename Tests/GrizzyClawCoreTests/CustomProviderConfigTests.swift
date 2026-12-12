import XCTest
import GrizzyClawCore

final class CustomProviderConfigTests: XCTestCase {
    func testParsesCustomProviderFieldsFromYamlDict() {
        let snap = UserConfigSnapshot(
            parsing: [
                "custom_provider_name": "my-gateway",
                "custom_provider_url": "http://127.0.0.1:9000/v1",
                "custom_provider_model": "gpt-local",
            ],
            configPath: URL(fileURLWithPath: "/tmp/grizzy-test-config.yaml")
        )
        XCTAssertEqual(snap.customProviderName, "my-gateway")
        XCTAssertEqual(snap.customProviderUrl, "http://127.0.0.1:9000/v1")
        XCTAssertEqual(snap.customProviderModel, "gpt-local")
        XCTAssertEqual(snap.effectiveCustomProviderId, "my-gateway")
        XCTAssertTrue(snap.hasCustomProviderConfigured)
    }

    func testBlankCustomNameFallsBackToCustom() {
        let snap = UserConfigSnapshot(
            parsing: [
                "custom_provider_name": "  ",
                "custom_provider_url": "http://localhost:8000/v1",
            ],
            configPath: URL(fileURLWithPath: "/tmp/grizzy-test-config.yaml")
        )
        XCTAssertEqual(snap.effectiveCustomProviderId, "custom")
        XCTAssertTrue(snap.hasCustomProviderConfigured)
    }

    func testEmptyUrlMeansNotConfigured() {
        let snap = UserConfigSnapshot(
            parsing: ["custom_provider_name": "x"],
            configPath: URL(fileURLWithPath: "/tmp/grizzy-test-config.yaml")
        )
        XCTAssertFalse(snap.hasCustomProviderConfigured)
    }
}
