import XCTest
@testable import GrizzyClawCore

final class PreferencesSearchCatalogTests: XCTestCase {
    func testEmptyQueryReturnsNoHits() {
        XCTAssertEqual(PreferencesSearchCatalog.hits(query: "   "), [])
        XCTAssertTrue(PreferencesSearchCatalog.matchingTabIndexes(query: "").isEmpty)
    }

    func testFindsMLXOnLLMProvidersTab() {
        let hits = PreferencesSearchCatalog.hits(query: "mlx")
        XCTAssertFalse(hits.isEmpty)
        XCTAssertTrue(hits.contains(where: { $0.tabIndex == 1 && $0.tabTitle == "LLM Providers" }))
        XCTAssertEqual(PreferencesSearchCatalog.matchingTabIndexes(query: "mlx"), [0, 1])
    }

    func testFindsGeminiProvider() {
        let hits = PreferencesSearchCatalog.hits(query: "gemini")
        XCTAssertTrue(hits.contains(where: { $0.tabIndex == 1 && $0.label == "Google Gemini" }))
    }

    func testFindsPrivacyOnSecurityTab() {
        let hits = PreferencesSearchCatalog.hits(query: "PII")
        XCTAssertTrue(hits.contains(where: { $0.tabIndex == 10 && $0.label == "Privacy Filter" }))
    }

    func testTabTitlesMatchExpectedCount() {
        XCTAssertEqual(PreferencesSearchCatalog.tabTitles.count, 12)
    }
}
