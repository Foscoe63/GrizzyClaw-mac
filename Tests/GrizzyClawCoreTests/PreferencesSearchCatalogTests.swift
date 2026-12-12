import XCTest
@testable import GrizzyClawCore

final class PreferencesSearchCatalogTests: XCTestCase {
    func testEmptyQueryReturnsNoHits() {
        XCTAssertEqual(PreferencesSearchCatalog.hits(query: "   "), [])
        XCTAssertTrue(PreferencesSearchCatalog.matchingTabIndexes(query: "").isEmpty)
    }

    func testFindsMLXOnLLMProvidersAndLocalModelsTabs() {
        let hits = PreferencesSearchCatalog.hits(query: "mlx")
        XCTAssertFalse(hits.isEmpty)
        XCTAssertTrue(hits.contains(where: { $0.tabIndex == 1 && $0.tabTitle == "LLM Providers" }))
        XCTAssertTrue(hits.contains(where: { $0.tabIndex == 13 && $0.tabTitle == "Local Models" }))
        XCTAssertTrue(PreferencesSearchCatalog.matchingTabIndexes(query: "mlx").contains(13))
    }

    func testFindsGeminiProvider() {
        let hits = PreferencesSearchCatalog.hits(query: "gemini")
        XCTAssertTrue(hits.contains(where: { $0.tabIndex == 1 && $0.label == "Google Gemini" }))
    }

    func testFindsPrivacyOnSecurityTab() {
        let hits = PreferencesSearchCatalog.hits(query: "PII")
        XCTAssertTrue(hits.contains(where: { $0.tabIndex == 10 && $0.label == "Privacy Filter" }))
    }

    func testFindsOrchestratorTab() {
        let hits = PreferencesSearchCatalog.hits(query: "orchestrator")
        XCTAssertTrue(hits.contains(where: { $0.tabIndex == 12 && $0.tabTitle == "Orchestrator" }))
        XCTAssertTrue(PreferencesSearchCatalog.matchingTabIndexes(query: "ram").contains(12))
    }

    func testFindsLocalModelsTab() {
        let hits = PreferencesSearchCatalog.hits(query: "local models")
        XCTAssertTrue(hits.contains(where: { $0.tabIndex == 13 && $0.tabTitle == "Local Models" }))
    }

    func testFindsAllowedDirectoriesTab() {
        let hits = PreferencesSearchCatalog.hits(query: "allowed directories")
        XCTAssertTrue(hits.contains(where: { $0.tabIndex == 14 && $0.tabTitle == "Allowed Directories" }))
        XCTAssertTrue(PreferencesSearchCatalog.matchingTabIndexes(query: "sandbox").contains(14))
    }

    func testTabTitlesMatchExpectedCount() {
        XCTAssertEqual(PreferencesSearchCatalog.tabTitles.count, 15)
    }
}
