import Foundation
import MLXLMCommon

/// Remembers the last ``ChatSession`` per model so the next turn of the *same* conversation can continue
/// from its KV cache instead of re-prefilling the whole prompt.
///
/// A session is continued only when the session's transcript is exactly the start of the incoming
/// conversation (same roles, text and tool calls); the remaining messages (a new user message, or the tool
/// results after a tool call) are then prefilled alone. `fork(history:)` with a different transcript does not
/// help: the library then reuses the cache only on an exact token match, which a re-rendered assistant turn
/// never gives.
actor MLXSessionStore {
    static let shared = MLXSessionStore()

    /// `ChatSession` guards its own cache access; the box only lets it cross the actor boundary.
    struct Handle: @unchecked Sendable { let session: ChatSession }

    struct Entry: Equatable, Sendable {
        let role: String
        let text: String
        /// Names of the native tool calls an assistant turn made (empty otherwise).
        let calls: [String]
        init(role: String, text: String, calls: [String] = []) {
            self.role = role
            self.text = text.trimmingCharacters(in: .whitespacesAndNewlines)
            self.calls = calls
        }
    }

    /// How many leading messages of `full` the session already holds, when its transcript is a strict prefix
    /// of `full` and the rest (new user message or tool results) can be sent as pending messages.
    static func consumedCount(transcript: [Entry], full: [Entry]) -> Int? {
        guard !transcript.isEmpty, full.count > transcript.count,
              Array(full.prefix(transcript.count)) == transcript
        else { return nil }
        let first = full[transcript.count].role
        guard first == "user" || first == "tool" else { return nil }
        return transcript.count
    }

    private struct Slot {
        let handle: Handle
        let transcript: [Entry]
    }

    private var slots: [String: Slot] = [:]

    /// A copy of the remembered session plus how many of `full`'s messages it already holds.
    func continuation(key: String, full: [Entry]) async -> (handle: Handle, consumed: Int)? {
        guard let slot = slots[key],
              let consumed = Self.consumedCount(transcript: slot.transcript, full: full)
        else { return nil }
        return (Handle(session: await slot.handle.session.fork()), consumed)
    }

    /// Keep `session` (its cache now includes the finished turn) with the transcript it holds.
    func remember(key: String, session: Handle, transcript: [Entry]) {
        slots[key] = Slot(handle: session, transcript: transcript)
    }

    /// Drop the cache after a cancelled or failed turn, or when memory must be freed.
    func forget(key: String) {
        slots[key] = nil
    }

    func clear() {
        slots.removeAll()
    }
}
