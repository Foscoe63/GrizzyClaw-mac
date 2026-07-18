import XCTest
@testable import GrizzyClawAgent

final class PrivacyFilterTests: XCTestCase {
    func testEmailRedaction() {
        let text = "Contact me at jane@example.com for details."
        let result = PrivacyFilter.redact(text)
        XCTAssertTrue(result.wasModified)
        XCTAssertEqual(result.redactedText, "Contact me at [REDACTED EMAIL] for details.")
        XCTAssertEqual(result.detections.count, 1)
        XCTAssertEqual(result.detections.first?.type, .email)
        XCTAssertFalse(result.hasCriticalPII)
    }

    func testPhoneRedaction() {
        let text = "Call (555) 123-4567 or 555.123.4567."
        let result = PrivacyFilter.redact(text)
        XCTAssertTrue(result.wasModified)
        let types = Set(result.detections.map(\.type))
        XCTAssertTrue(types.contains(.phone))
    }

    func testSSNRedaction() {
        let text = "SSN: 123-45-6789"
        let result = PrivacyFilter.redact(text)
        XCTAssertTrue(result.wasModified)
        XCTAssertEqual(result.detections.count, 1)
        XCTAssertEqual(result.detections.first?.type, .ssn)
        XCTAssertTrue(result.hasCriticalPII)
    }

    func testCreditCardRedaction() {
        let text = "Card 4111 1111 1111 1111"
        let result = PrivacyFilter.redact(text)
        XCTAssertTrue(result.wasModified)
        XCTAssertEqual(result.detections.count, 1)
        XCTAssertEqual(result.detections.first?.type, .creditCard)
    }

    func testAPIKeyRedaction() {
        let text = "key = sk-abcdef1234567890abcdef"
        let result = PrivacyFilter.redact(text)
        XCTAssertTrue(result.wasModified)
        XCTAssertEqual(result.detections.count, 1)
        XCTAssertEqual(result.detections.first?.type, .apiKey)
    }

    func testIPAddressRedaction() {
        let text = "Server at 192.168.1.1 is up."
        let result = PrivacyFilter.redact(text)
        XCTAssertTrue(result.wasModified)
        XCTAssertEqual(result.detections.count, 1)
        XCTAssertEqual(result.detections.first?.type, .ipAddress)
    }

    func testContainsPII() {
        XCTAssertTrue(PrivacyFilter.containsPII("My email is a@b.com"))
        XCTAssertFalse(PrivacyFilter.containsPII("Hello world"))
    }

    func testCustomSettings() {
        let settings = PrivacyFilterSettings(enabled: false, redactBeforeCloudSend: false, failClosed: false, minimumConfidence: 0.9, enabledTypes: [.email])
        let result = PrivacyFilter.redact("a@b.com", settings: settings)
        XCTAssertFalse(result.wasModified)
    }

    func testDuplicateDetection() {
        let text = "Email jane@example.com and again jane@example.com"
        let result = PrivacyFilter.redact(text)
        XCTAssertEqual(result.detections.count, 1)
    }

    func testNoModificationWhenEmpty() {
        let result = PrivacyFilter.redact("")
        XCTAssertFalse(result.wasModified)
    }

    func testSettingsEquality() {
        XCTAssertEqual(PrivacyFilterSettings.default, PrivacyFilterSettings.default)
    }

    func testApplyForSendRedactsEmail() throws {
        let out = try PrivacyFilter.applyForSend("Contact jane@example.com")
        XCTAssertEqual(out, "Contact [REDACTED EMAIL]")
    }

    func testApplyForSendFailClosedBlocksCriticalPII() {
        XCTAssertThrowsError(
            try PrivacyFilter.applyForSend("key = sk-abcdef1234567890abcdef")
        ) { error in
            guard case PrivacyFilterBlockedError.criticalPII = error else {
                return XCTFail("expected PrivacyFilterBlockedError, got \(error)")
            }
        }
    }

    func testApplyForSendAllowsCriticalWhenFailClosedOff() throws {
        let settings = PrivacyFilterSettings(failClosed: false)
        let out = try PrivacyFilter.applyForSend("key = sk-abcdef1234567890abcdef", settings: settings)
        XCTAssertTrue(out.contains("[REDACTED API_KEY]"))
    }

    func testApplyForSendSkipsRedactionWhenDisabled() throws {
        let settings = PrivacyFilterSettings(
            redactBeforeCloudSend: false,
            failClosed: false
        )
        let out = try PrivacyFilter.applyForSend("Contact jane@example.com", settings: settings)
        XCTAssertEqual(out, "Contact jane@example.com")
    }
}
