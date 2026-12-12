import Foundation

/// Mirrors `grizzyclaw/agent/context_utils.py` (`trim_session` + priority markers).
public enum SessionTrim {
    static let priorityMarkers: [String] = [
        "[Tool result",
        "TOOL_CALL",
        "BROWSER_ACTION",
        "SCHEDULE_TASK",
        "MEMORY_SAVE",
        "EXEC_COMMAND",
        "\u{2692}", // 🔧
    ]

    public static func messageHasPriorityContent(_ message: ChatMessage) -> Bool {
        priorityMarkers.contains { message.content.contains($0) }
    }

    /// Drop oldest turns first while preserving recent tail and older high-value tool-heavy turns.
    /// Always keeps the latest user prompt — Qwen/Ornith Hugging Face chat templates call
    /// `raise_exception('No user query found in messages.')` when the window is only assistant/tool turns.
    public static func trim(_ session: [ChatMessage], maxMessages: Int) -> [ChatMessage] {
        guard maxMessages > 0 else { return [] }
        guard session.count > maxMessages else { return session }

        let recentCount = max(maxMessages - 4, maxMessages / 2)
        let recent = Array(session.suffix(recentCount))
        let older = Array(session.dropLast(recentCount))

        let prioritySlots = maxMessages - recent.count
        let kept: [ChatMessage]
        if prioritySlots <= 0 {
            kept = recent
        } else {
            let priorityInOlder = older.filter { messageHasPriorityContent($0) }
            kept = Array(priorityInOlder.suffix(prioritySlots)) + recent
        }

        return ensureLatestUserKept(from: session, trimmed: kept, maxMessages: maxMessages)
    }

    /// Like ``trim(_:maxMessages:)`` but drops old messages in blocks of `chunk`, so the start of the window
    /// stays put for several turns in a row. A local model's KV cache can then keep covering the whole
    /// retained history instead of being rebuilt every turn once the chat is long. The window always starts
    /// at a user message and keeps the latest user prompt. Older tool-heavy turns are not preserved.
    public static func trimChunked(_ session: [ChatMessage], maxMessages: Int, chunk: Int = 8) -> [ChatMessage] {
        guard maxMessages > 0 else { return [] }
        guard session.count > maxMessages else { return session }
        let step = max(1, min(chunk, maxMessages / 2))
        let over = session.count - maxMessages
        var start = ((over + step - 1) / step) * step
        while start < session.count, session[start].role != .user { start += 1 }
        guard start < session.count else { return trim(session, maxMessages: maxMessages) }
        return ensureLatestUserKept(
            from: session, trimmed: Array(session[start...]), maxMessages: maxMessages)
    }

    static func ensureLatestUserKept(
        from session: [ChatMessage],
        trimmed: [ChatMessage],
        maxMessages: Int
    ) -> [ChatMessage] {
        guard let lastUser = session.last(where: { $0.role == .user }) else { return trimmed }
        if trimmed.contains(where: { $0.id == lastUser.id }) {
            return trimmed
        }
        let rest = trimmed.filter { $0.id != lastUser.id }
        let budget = max(0, maxMessages - 1)
        return [lastUser] + Array(rest.suffix(budget))
    }
}
