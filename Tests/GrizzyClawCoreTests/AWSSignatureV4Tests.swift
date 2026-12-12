import XCTest
@testable import GrizzyClawCore

final class AWSSignatureV4Tests: XCTestCase {
    func testSignsAuthorizationHeader() {
        var req = URLRequest(url: URL(string: "https://bedrock-runtime.us-east-1.amazonaws.com/openai/v1/chat/completions")!)
        req.httpMethod = "POST"
        req.httpBody = Data(#"{"model":"x"}"#.utf8)
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let creds = AWSSigV4Credentials(
            accessKeyId: "AKIATEST",
            secretAccessKey: "wJalrXUtnFEMI/K7MDENG+bPxRfiCYEXAMPLEKEY",
            region: "us-east-1",
            service: "bedrock"
        )
        let date = ISO8601DateFormatter().date(from: "2015-08-30T12:36:00Z") ?? Date(timeIntervalSince1970: 1_441_000_000)
        AWSSignatureV4.sign(request: &req, credentials: creds, date: date)
        let auth = req.value(forHTTPHeaderField: "Authorization") ?? ""
        XCTAssertTrue(auth.hasPrefix("AWS4-HMAC-SHA256 Credential=AKIATEST/"))
        XCTAssertTrue(auth.contains("/us-east-1/bedrock/aws4_request"))
        XCTAssertTrue(auth.contains("SignedHeaders="))
        XCTAssertTrue(auth.contains("Signature="))
        XCTAssertEqual(req.value(forHTTPHeaderField: "X-Amz-Date")?.count, 16)
    }

    func testURIEncodeKeepsSlashInPath() {
        XCTAssertEqual(AWSSignatureV4.awsURIEncode("/openai/v1/chat", path: true), "/openai/v1/chat")
        XCTAssertTrue(AWSSignatureV4.awsURIEncode("a b", path: false).contains("%20"))
    }
}

final class MemoryHybridSearchTests: XCTestCase {
    func testRRFPrefersConsensus() {
        let ids = MemoryHybridSearch.reciprocalRankFusion(
            textIDs: ["a", "b"],
            vectorIDs: ["b", "c"],
            limit: 3
        )
        XCTAssertEqual(ids.first, "b")
        XCTAssertEqual(Set(ids), ["a", "b", "c"])
    }

    func testFTSQueryQuotesTokens() {
        XCTAssertEqual(MemoryHybridSearch.ftsQuery(from: "SwiftUI canvas"), "\"SwiftUI\" \"canvas\"")
        XCTAssertNil(MemoryHybridSearch.ftsQuery(from: "a"))
    }
}

final class TelegramChatLogTests: XCTestCase {
    func testAppendAndHistory() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("tg-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        TelegramChatLog.append(
            TelegramChatMessage(messageId: 1, chatId: "99", username: "ada", text: "hi"),
            url: url
        )
        TelegramChatLog.append(
            TelegramChatMessage(messageId: 2, chatId: "99", text: "there"),
            url: url
        )
        TelegramChatLog.append(
            TelegramChatMessage(chatId: "100", text: "other"),
            url: url
        )
        let history = TelegramChatLog.history(chatId: "99", url: url)
        XCTAssertEqual(history.map(\.text), ["hi", "there"])
        XCTAssertEqual(TelegramChatLog.listChats(url: url).first, "100")
    }
}

final class SkillMarketplaceRemoteTests: XCTestCase {
    func testDecodeRemoteRatings() throws {
        let json = """
        [{"id":"code-review","name":"Code review","description":"Review diffs","enabled_skills_add":["code_review"],"average_rating":4.5,"rating_count":10,"install_count":42}]
        """
        let entries = try SkillMarketplaceLoader.decodeCatalog(Data(json.utf8))
        XCTAssertEqual(entries.first?.id, "code-review")
        XCTAssertEqual(entries.first?.installCount, 42)
        XCTAssertEqual(entries.first?.ratingCount, 10)
    }

    func testMergePrefersLocalRatings() {
        let local = [SkillMarketplaceEntry(id: "merge-test-a", name: "A", description: "", enabledSkillsAdd: [], averageRating: 5, ratingCount: 2, installCount: 1)]
        let remote = [SkillMarketplaceEntry(id: "merge-test-a", name: "Remote A", description: "d", enabledSkillsAdd: ["x"], averageRating: 3, ratingCount: 50, installCount: 9)]
        let merged = SkillMarketplaceLoader.merge(local: local, remote: remote)
        XCTAssertEqual(merged.first?.name, "A")
        XCTAssertEqual(merged.first?.averageRating ?? 0, 5, accuracy: 0.01)
    }
}
