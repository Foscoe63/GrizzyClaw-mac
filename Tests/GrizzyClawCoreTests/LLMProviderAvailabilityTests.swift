import XCTest
import GrizzyClawCore

final class LLMProviderAvailabilityTests: XCTestCase {
    func testDefaultProvidersEnabledExceptLmStudioV1() {
        XCTAssertTrue(LLMProviderAvailability.isEnabled("ollama", disabled: [], lmstudioV1LegacyEnabled: false))
        XCTAssertTrue(LLMProviderAvailability.isEnabled("lmstudio", disabled: [], lmstudioV1LegacyEnabled: false))
        XCTAssertFalse(LLMProviderAvailability.isEnabled("lmstudio_v1", disabled: [], lmstudioV1LegacyEnabled: false))
        XCTAssertTrue(LLMProviderAvailability.isEnabled("lmstudio_v1", disabled: [], lmstudioV1LegacyEnabled: true))
    }

    func testDisabledListHidesProvider() {
        let disabled: Set<String> = ["openai", "anthropic"]
        XCTAssertFalse(LLMProviderAvailability.isEnabled("openai", disabled: disabled, lmstudioV1LegacyEnabled: false))
        XCTAssertTrue(LLMProviderAvailability.isEnabled("ollama", disabled: disabled, lmstudioV1LegacyEnabled: false))
    }

    func testCanonicalizeAliases() {
        XCTAssertEqual(LLMProviderAvailability.canonicalize("lmstudio-v1"), "lmstudio_v1")
        XCTAssertEqual(LLMProviderAvailability.canonicalize("OpenCode-Zen"), "opencode_zen")
        XCTAssertEqual(LLMProviderAvailability.canonicalize("azure_openai"), "azure")
    }

    func testParseDisabledCommaAndArray() {
        XCTAssertEqual(LLMProviderAvailability.parseDisabled("openai, anthropic"), ["openai", "anthropic"])
        XCTAssertEqual(LLMProviderAvailability.parseDisabled(["OpenAI", "lmstudio-v1"]), ["openai", "lmstudio_v1"])
    }

    func testCustomNameSharesDisableFlag() {
        let disabled: Set<String> = ["my-gateway"]
        XCTAssertFalse(
            LLMProviderAvailability.isEnabled(
                "custom",
                disabled: disabled,
                lmstudioV1LegacyEnabled: false,
                customProviderName: "my-gateway"
            )
        )
        XCTAssertFalse(
            LLMProviderAvailability.isEnabled(
                "my-gateway",
                disabled: ["custom"],
                lmstudioV1LegacyEnabled: false,
                customProviderName: "my-gateway"
            )
        )
    }

    func testSnapshotParsesDisabledList() {
        let snap = UserConfigSnapshot(
            parsing: [
                "llm_providers_disabled": ["openai", "omlx"],
                "lmstudio_v1_enabled": true,
            ],
            configPath: URL(fileURLWithPath: "/tmp/grizzy-test-config.yaml")
        )
        XCTAssertFalse(snap.isLlmProviderEnabled("openai"))
        XCTAssertTrue(snap.isLlmProviderEnabled("ollama"))
        XCTAssertTrue(snap.isLlmProviderEnabled("lmstudio_v1"))
        XCTAssertFalse(snap.isLlmProviderEnabled("omlx"))
    }
}
