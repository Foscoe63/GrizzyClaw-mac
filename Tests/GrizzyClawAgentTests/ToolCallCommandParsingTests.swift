import XCTest
@testable import GrizzyClawAgent

final class ToolCallCommandParsingTests: XCTestCase {
    func testLooseMcpJsonWithoutToolCallPrefix() {
        let raw = #"commentary to=fast-filesystem[id=4XR564]json{"mcp":"ddg-search[id=8F800K]","tool":"search","arguments":{}}"#
        let objs = ToolCallCommandParsing.findToolCallJsonObjects(in: raw)
        XCTAssertEqual(objs.count, 1)
        let data = objs[0].data(using: .utf8)!
        let obj = try! JSONSerialization.jsonObject(with: data) as! [String: Any]
        XCTAssertEqual(ToolCallCommandParsing.normalizeMcpIdentifier((obj["mcp"] as? String)!), "ddg-search")
        XCTAssertEqual(ToolCallCommandParsing.normalizeMcpIdentifier((obj["tool"] as? String)!), "search")
    }

    func testStripRemovesLooseJsonAndPreamble() {
        let raw = #"commentary to=fast-filesystem[id=4XR564]json{"mcp":"ddg-search","tool":"search","arguments":{}}"#
        let stripped = ToolCallCommandParsing.stripToolCallBlocks(raw)
        XCTAssertTrue(stripped.isEmpty || stripped.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    func testExplicitToolCallStillWorks() {
        let raw = #"I'll search. TOOL_CALL = {"mcp":"ddg-search","tool":"search","arguments":{"query":"iran"}}"#
        let objs = ToolCallCommandParsing.findToolCallJsonObjects(in: raw)
        XCTAssertEqual(objs.count, 1)
    }

    /// Built-in MLX (and similar local models) often emit only args JSON after `commentary to=server[id].tool json`.
    func testCommentaryRoutedArgsOnlyJson() {
        let raw = #"commentary to=ddg-search[id=8F800K].search json{"query":"latest news Iran conflict"}"#
        let objs = ToolCallCommandParsing.findToolCallJsonObjects(in: raw)
        XCTAssertEqual(objs.count, 1)
        let data = objs[0].data(using: .utf8)!
        let obj = try! JSONSerialization.jsonObject(with: data) as! [String: Any]
        XCTAssertEqual(obj["mcp"] as? String, "ddg-search")
        XCTAssertEqual(obj["tool"] as? String, "search")
        let args = obj["arguments"] as! [String: Any]
        XCTAssertEqual(args["query"] as? String, "latest news Iran conflict")
        let stripped = ToolCallCommandParsing.stripToolCallBlocks(raw)
        XCTAssertTrue(stripped.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    /// Some models use ` tool=search ` instead of `.search` before the args JSON.
    func testCommentaryRoutedToolEqualsBeforeJson() {
        let raw = #"commentary to=ddg-search[id=8F800K] tool=search json{"query":"latest news Iran conflict"}"#
        let objs = ToolCallCommandParsing.findToolCallJsonObjects(in: raw)
        XCTAssertEqual(objs.count, 1)
        let data = objs[0].data(using: .utf8)!
        let obj = try! JSONSerialization.jsonObject(with: data) as! [String: Any]
        XCTAssertEqual(obj["mcp"] as? String, "ddg-search")
        XCTAssertEqual(obj["tool"] as? String, "search")
        let args = obj["arguments"] as! [String: Any]
        XCTAssertEqual(args["query"] as? String, "latest news Iran conflict")
        let stripped = ToolCallCommandParsing.stripToolCallBlocks(raw)
        XCTAssertTrue(stripped.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    func testCommentaryRoutedArgumentsKeyword() {
        let raw = #"commentary to=ddg-search[id=8F800K].search arguments{"query":"latest news Iran conflict"}"#
        let objs = ToolCallCommandParsing.findToolCallJsonObjects(in: raw)
        XCTAssertEqual(objs.count, 1)
        let data = objs[0].data(using: .utf8)!
        let obj = try! JSONSerialization.jsonObject(with: data) as! [String: Any]
        XCTAssertEqual(obj["mcp"] as? String, "ddg-search")
        XCTAssertEqual(obj["tool"] as? String, "search")
        let args = obj["arguments"] as! [String: Any]
        XCTAssertEqual(args["query"] as? String, "latest news Iran conflict")
        let stripped = ToolCallCommandParsing.stripToolCallBlocks(raw)
        XCTAssertTrue(stripped.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    func testMalformedEscapedKeyBeforeColon() {
        let raw = #"TOOL_CALL = { "mcp": "fast-filesystem", "tool": "fast_list_allowed_directories", "arguments\": {} }"#
        let objs = ToolCallCommandParsing.findToolCallJsonObjects(in: raw)
        XCTAssertEqual(objs.count, 1)
        let obj = ToolCallCommandParsing.parseToolCallPayload(objs[0])!
        XCTAssertEqual(ToolCallCommandParsing.normalizeMcpIdentifier((obj["mcp"] as? String)!), "fast-filesystem")
        XCTAssertEqual(ToolCallCommandParsing.normalizeMcpIdentifier((obj["tool"] as? String)!), "fast_list_allowed_directories")
        let stripped = ToolCallCommandParsing.stripToolCallBlocks(raw)
        XCTAssertTrue(stripped.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    func testMalformedBrokenEmptyArgumentsObject() {
        let raw = #"TOOL_CALL = { "mcp": "fast-filesystem", "tool":"fast_list_allowed_directories","arguments":{"}"}"#
        let objs = ToolCallCommandParsing.findToolCallJsonObjects(in: raw)
        XCTAssertEqual(objs.count, 1)
        guard let obj = ToolCallCommandParsing.parseToolCallPayload(objs[0]) else {
            XCTFail("expected parseable payload")
            return
        }
        XCTAssertEqual(ToolCallCommandParsing.normalizeMcpIdentifier((obj["mcp"] as? String)!), "fast-filesystem")
        XCTAssertEqual(ToolCallCommandParsing.normalizeMcpIdentifier((obj["tool"] as? String)!), "fast_list_allowed_directories")
        XCTAssertEqual((obj["arguments"] as? [String: Any])?.count, 0)
    }

    func testRegexFallbackExtractsMcpAndToolWhenJsonInvalid() {
        let body = #"{"mcp":"mac-shell","tool":"execute_command","arguments":{" totally broken"#
        let obj = ToolCallCommandParsing.parseToolCallPayload(body)!
        XCTAssertEqual(obj["mcp"] as? String, "mac-shell")
        XCTAssertEqual(obj["tool"] as? String, "execute_command")
        XCTAssertEqual((obj["arguments"] as? [String: Any])?.count, 0)
    }

    func testTruncatedToolCallEqualsDoesNotTrap() {
        let malformed = [
            "TOOL_CALL =",
            "prefix TOOL_CALL =",
            "**TOOL_CALL =",
            "TOOL_CALL = ```",
        ]
        for raw in malformed {
            XCTAssertNoThrow(ToolCallCommandParsing.findToolCallJsonObjects(in: raw))
            XCTAssertNoThrow(ToolCallCommandParsing.stripToolCallBlocks(raw))
        }
        XCTAssertTrue(ToolCallCommandParsing.findToolCallJsonObjects(in: "TOOL_CALL =").isEmpty)
    }

    func testCommentaryRoutedServerOnlyJson() {
        let raw = #"commentary to=ddg-search json{"query":"latest news Iran conflict 2026","topn":10}"#
        let objs = ToolCallCommandParsing.findToolCallJsonObjects(in: raw)
        XCTAssertEqual(objs.count, 1)
        let data = objs[0].data(using: .utf8)!
        let obj = try! JSONSerialization.jsonObject(with: data) as! [String: Any]
        XCTAssertEqual(obj["mcp"] as? String, "ddg-search")
        XCTAssertNil(obj["tool"])
        let args = obj["arguments"] as! [String: Any]
        XCTAssertEqual(args["query"] as? String, "latest news Iran conflict 2026")
        XCTAssertEqual(args["topn"] as? Int, 10)
        let stripped = ToolCallCommandParsing.stripToolCallBlocks(raw)
        XCTAssertTrue(stripped.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    func testXmlToolCallBlockParsed() {
        let raw = """
        I'll run the script.
        <tool_call>
        {"mcp":"mac-shell","tool":"execute_command","arguments":{"command":"bash","args":["/Users/ewg/bin/security_audit.sh"]}}
        </tool_call>
        """
        let objs = ToolCallCommandParsing.findToolCallJsonObjects(in: raw)
        XCTAssertEqual(objs.count, 1)
        let obj = ToolCallCommandParsing.parseToolCallPayload(objs[0])!
        XCTAssertEqual(obj["mcp"] as? String, "mac-shell")
        XCTAssertEqual(obj["tool"] as? String, "execute_command")
        let args = obj["arguments"] as! [String: Any]
        XCTAssertEqual(args["command"] as? String, "bash")
        XCTAssertTrue(ToolCallCommandParsing.looksLikeToolCallAttempt(in: raw))
        let stripped = ToolCallCommandParsing.stripToolCallBlocks(raw)
        XCTAssertTrue(stripped.contains("I'll run the script"))
        XCTAssertFalse(stripped.contains("<tool_call>"))
    }

    func testAtMentionToolCallParsed() {
        let raw = #"I'll remove it. @grizzyclaw.delete_scheduled_task {"task_id":"task_8696d485"}"#
        let objs = ToolCallCommandParsing.findToolCallJsonObjects(in: raw)
        XCTAssertEqual(objs.count, 1)
        let obj = ToolCallCommandParsing.parseToolCallPayload(objs[0])!
        XCTAssertEqual(obj["mcp"] as? String, "grizzyclaw")
        XCTAssertEqual(obj["tool"] as? String, "delete_scheduled_task")
        let args = obj["arguments"] as! [String: Any]
        XCTAssertEqual(args["task_id"] as? String, "task_8696d485")
        XCTAssertTrue(ToolCallCommandParsing.looksLikeToolCallAttempt(in: raw))
        let stripped = ToolCallCommandParsing.stripToolCallBlocks(raw)
        XCTAssertTrue(stripped.contains("I'll remove it"))
        XCTAssertFalse(stripped.contains("@grizzyclaw"))
    }

    func testEmptyXmlToolCallDetectedAsAttempt() {
        let raw = "Waiting.\n<tool_call>\n</tool_call>\n"
        XCTAssertTrue(ToolCallCommandParsing.looksLikeToolCallAttempt(in: raw))
        XCTAssertTrue(ToolCallCommandParsing.findToolCallJsonObjects(in: raw).isEmpty)
    }
}
