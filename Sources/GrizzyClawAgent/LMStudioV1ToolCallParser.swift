import Foundation

/// Accumulates native `/api/v1/chat` SSE tool-call events into ``NativeToolCall`` records.
/// See https://lmstudio.ai/docs/developer/rest/streaming-events (`tool_call.*`, `chat.end`).
public final class LMStudioV1ToolCallParser: @unchecked Sendable {
    public private(set) var calls: [NativeToolCall] = []
    public private(set) var responseId: String?
    public private(set) var usage: [String: Any]?

    private var pendingId: String?
    private var pendingName: String?
    private var pendingArgsJSON: String = ""

    public init() {}

    /// Ingests one SSE JSON object. Returns message text delta when present.
    @discardableResult
    public func ingest(eventType: String, obj: [String: Any]) -> String? {
        let type = eventType.trimmingCharacters(in: .whitespacesAndNewlines)
        if type == "tool_call.start" || type.hasSuffix("tool_call.start") {
            flushPendingIfComplete()
            pendingId = stringValue(obj["id"]) ?? stringValue(obj["tool_call_id"]) ?? UUID().uuidString
            pendingName = stringValue(obj["tool"]) ?? stringValue(obj["name"])
            pendingArgsJSON = ""
            if let args = obj["arguments"] {
                pendingArgsJSON = Self.jsonString(from: args)
            }
            return nil
        }
        if type == "tool_call.arguments" || type.hasSuffix("tool_call.arguments") {
            if pendingName == nil {
                pendingName = stringValue(obj["tool"]) ?? stringValue(obj["name"])
            }
            if pendingId == nil {
                pendingId = stringValue(obj["id"]) ?? stringValue(obj["tool_call_id"]) ?? UUID().uuidString
            }
            if let args = obj["arguments"] {
                pendingArgsJSON = Self.jsonString(from: args)
            } else if let delta = stringValue(obj["delta"]), !delta.isEmpty {
                pendingArgsJSON += delta
            }
            return nil
        }
        if type == "tool_call.end" || type.hasSuffix("tool_call.end") {
            if pendingName == nil {
                pendingName = stringValue(obj["tool"]) ?? stringValue(obj["name"])
            }
            if let args = obj["arguments"] {
                pendingArgsJSON = Self.jsonString(from: args)
            }
            flushPendingIfComplete()
            return nil
        }
        if type == "chat.end" || type.hasSuffix(".end") && type.contains("chat") {
            ingestChatEnd(obj)
            return nil
        }
        if type == "tool_call.success" || type == "tool_call.failure" {
            // LM Studio executed the tool itself (integrations). Do not re-queue for GrizzyClaw.
            flushPendingIfComplete()
            pendingId = nil
            pendingName = nil
            pendingArgsJSON = ""
            return nil
        }
        return nil
    }

    public func finish() {
        flushPendingIfComplete()
    }

    private func ingestChatEnd(_ obj: [String: Any]) {
        if let rid = stringValue(obj["response_id"]) {
            responseId = rid
        }
        if let usageObj = obj["usage"] as? [String: Any] {
            usage = usageObj
        }
        let result = obj["result"] as? [String: Any]
        if responseId == nil, let rid = stringValue(result?["response_id"]) {
            responseId = rid
        }
        if usage == nil, let stats = result?["stats"] as? [String: Any] {
            var mapped: [String: Any] = [:]
            if let n = stats["input_tokens"] { mapped["prompt_tokens"] = n }
            if let n = stats["total_output_tokens"] { mapped["completion_tokens"] = n }
            if !mapped.isEmpty {
                let prompt = (mapped["prompt_tokens"] as? NSNumber)?.intValue
                    ?? (mapped["prompt_tokens"] as? Int) ?? 0
                let completion = (mapped["completion_tokens"] as? NSNumber)?.intValue
                    ?? (mapped["completion_tokens"] as? Int) ?? 0
                mapped["total_tokens"] = prompt + completion
                usage = mapped
            }
        }
        if let output = result?["output"] as? [[String: Any]] {
            for item in output {
                let kind = (item["type"] as? String ?? "").lowercased()
                guard kind == "tool_call" || kind == "function_call" else { continue }
                // Skip if LM Studio already ran it (has output).
                if let out = item["output"] as? String, !out.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    continue
                }
                let name = stringValue(item["tool"]) ?? stringValue(item["name"]) ?? ""
                guard !name.isEmpty else { continue }
                let id = stringValue(item["id"]) ?? stringValue(item["tool_call_id"]) ?? UUID().uuidString
                let args = item["arguments"] != nil ? Self.jsonString(from: item["arguments"]!) : "{}"
                appendUnique(NativeToolCall(id: id, name: name, argumentsJSON: args))
            }
        }
        flushPendingIfComplete()
    }

    private func flushPendingIfComplete() {
        guard let name = pendingName, !name.isEmpty else { return }
        let id = pendingId ?? UUID().uuidString
        let args = pendingArgsJSON.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "{}"
            : pendingArgsJSON
        appendUnique(NativeToolCall(id: id, name: name, argumentsJSON: args))
        pendingId = nil
        pendingName = nil
        pendingArgsJSON = ""
    }

    private func appendUnique(_ call: NativeToolCall) {
        if calls.contains(where: { $0.id == call.id && $0.name == call.name }) { return }
        calls.append(call)
    }

    private func stringValue(_ value: Any?) -> String? {
        guard let value else { return nil }
        if let s = value as? String {
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty ? nil : t
        }
        return nil
    }

    static func jsonString(from value: Any) -> String {
        if let s = value as? String { return s }
        if JSONSerialization.isValidJSONObject(value),
           let data = try? JSONSerialization.data(withJSONObject: value),
           let s = String(data: data, encoding: .utf8)
        {
            return s
        }
        return "{}"
    }
}
