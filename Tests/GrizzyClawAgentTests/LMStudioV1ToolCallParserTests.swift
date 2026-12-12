import XCTest
@testable import GrizzyClawAgent

final class LMStudioV1ToolCallParserTests: XCTestCase {
    func testStartAndArgumentsBecomeNativeCall() {
        let parser = LMStudioV1ToolCallParser()
        parser.ingest(eventType: "tool_call.start", obj: [
            "type": "tool_call.start",
            "tool": "grizzyclaw__get_status",
            "id": "tc_1",
        ])
        parser.ingest(eventType: "tool_call.arguments", obj: [
            "type": "tool_call.arguments",
            "tool": "grizzyclaw__get_status",
            "arguments": ["query": "uptime"],
        ])
        parser.finish()
        XCTAssertEqual(parser.calls.count, 1)
        XCTAssertEqual(parser.calls[0].id, "tc_1")
        XCTAssertEqual(parser.calls[0].name, "grizzyclaw__get_status")
        XCTAssertTrue(parser.calls[0].argumentsJSON.contains("uptime"))
    }

    func testChatEndToolCallWithoutOutputIsQueued() {
        let parser = LMStudioV1ToolCallParser()
        parser.ingest(eventType: "chat.end", obj: [
            "type": "chat.end",
            "response_id": "resp_abc",
            "result": [
                "output": [
                    [
                        "type": "tool_call",
                        "tool": "mac-shell__execute_command",
                        "arguments": ["command": "ls"],
                    ],
                    ["type": "message", "content": "Working…"],
                ],
                "stats": ["input_tokens": 10, "total_output_tokens": 4],
            ],
        ])
        XCTAssertEqual(parser.calls.count, 1)
        XCTAssertEqual(parser.calls[0].name, "mac-shell__execute_command")
        XCTAssertEqual(parser.responseId, "resp_abc")
        XCTAssertEqual(parser.usage?["prompt_tokens"] as? Int, 10)
    }

    func testChatEndToolCallWithOutputIsSkipped() {
        let parser = LMStudioV1ToolCallParser()
        parser.ingest(eventType: "chat.end", obj: [
            "type": "chat.end",
            "result": [
                "output": [[
                    "type": "tool_call",
                    "tool": "model_search",
                    "arguments": ["limit": 1],
                    "output": "already ran",
                ]],
            ],
        ])
        XCTAssertTrue(parser.calls.isEmpty)
    }

    func testToolFollowUpInputUsesToolTextWhenStateful() {
        let convo = [
            ChatMessage(role: .user, content: "status?"),
            ChatMessage(role: .assistant, content: "", nativeToolCalls: [
                NativeToolCallRecord(id: "1", name: "grizzyclaw__get_status", argumentsJSON: "{}"),
            ]),
            ChatMessage(role: .tool, content: "ok: up", toolCallId: "1"),
        ]
        let (input, _) = LMStudioV1StreamClient.messagesToV1InputAndSystem(
            systemPrompt: "sys",
            conversation: convo,
            previousResponseId: "resp_1"
        )
        XCTAssertEqual(input as? String, "ok: up")
    }

    func testToolFollowUpInputFoldsWhenStateless() {
        let convo = [
            ChatMessage(role: .user, content: "status?"),
            ChatMessage(role: .tool, content: "ok: up"),
        ]
        let (input, _) = LMStudioV1StreamClient.messagesToV1InputAndSystem(
            systemPrompt: "",
            conversation: convo,
            previousResponseId: nil
        )
        let text = try? XCTUnwrap(input as? String)
        XCTAssertTrue(text?.contains("status?") == true)
        XCTAssertTrue(text?.contains("ok: up") == true)
    }
}
