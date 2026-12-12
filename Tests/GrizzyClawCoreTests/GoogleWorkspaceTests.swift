import XCTest
@testable import GrizzyClawCore

final class GoogleWorkspaceTests: XCTestCase {
    func testGmailDraftRequiresRecipientAndBody() {
        XCTAssertThrowsError(try GmailDraft.parse(title: "s", body: "{\"body\":\"hi\"}"))
        XCTAssertThrowsError(try GmailDraft.parse(title: "s", body: "{\"to\":\"a@b.com\"}"))
        XCTAssertThrowsError(try GmailDraft.parse(title: "s", body: "{\"to\":\"nope\",\"body\":\"x\"}"))
        let d = try? GmailDraft.parse(title: "Hello", body: "{\"to\":\"a@b.com, c@d.com\",\"body\":\"x\"}")
        XCTAssertEqual(d?.to.count, 2)
        XCTAssertEqual(d?.subject, "Hello")
    }

    func testRawMessageIsBase64URLWithoutPadding() throws {
        let raw = GmailDraft(to: ["a@b.com"], subject: "Café", body: "x").rawMessage()
        XCTAssertFalse(raw.contains("=") || raw.contains("+") || raw.contains("/"))
        let decoded = String(data: try XCTUnwrap(Data(base64URL: raw)), encoding: .utf8) ?? ""
        XCTAssertTrue(decoded.contains("To: a@b.com"))
        XCTAssertTrue(decoded.contains("=?UTF-8?B?"))
    }

    func testCalendarReadQueryDefaultsAndRange() {
        let q = CalendarReadQueryParser.parse("2026-09-01..2026-09-30")
        XCTAssertTrue(q.url().contains("timeMin"))
        XCTAssertEqual(CalendarReadQueryParser.parse("").calendarId, "primary")
    }

    func testCalendarEventNeedsStart() {
        XCTAssertThrowsError(try CalendarEventDraft.parse(title: "Lunch", body: "{}"))
    }

    func testScopesAndSlugs() {
        let scopes = GoogleWorkspaceClient.requiredScopes
        XCTAssertTrue(scopes.contains("https://www.googleapis.com/auth/gmail.modify"))
        XCTAssertTrue(scopes.contains("https://www.googleapis.com/auth/calendar"))
        XCTAssertTrue(GoogleOAuth.isGooglePlugin("google-calendar"))
    }

    func testApiErrorHints() {
        let body = Data("{\"error\":{\"message\":\"Gmail API has not been used in project 1\"}}".utf8)
        XCTAssertTrue(GoogleWorkspaceClient.apiErrorMessage(status: 403, body: body).contains("not enabled"))
        XCTAssertTrue(GoogleWorkspaceClient.apiErrorMessage(status: 401, body: Data()).contains("sign in again"))
    }

    func testWriteToolsGated() {
        XCTAssertTrue(GoogleToolDescriptors.writeToolNames.contains("gmail_send"))
        XCTAssertFalse(GoogleToolDescriptors.writeToolNames.contains("gmail_search"))
    }
}
