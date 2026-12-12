import Foundation
import MLXLMCommon

/// Remembers the last ``ChatSession`` per model so the next turn of the *same* conversation can continue
/// from its KV cache instead of re-prefilling the whole prompt.
///
/// A session is continued only when the incoming history is exactly what the session already holds (same
/// roles and text). `fork(history:)` with a different transcript does not help: the library then reuses the
/// cache only on an exact token match, which a re-rendered assistant turn never gives.
actor MLXSessionStore {
    static let shared = MLXSessionStore()

    /// `ChatSession` guards its own cache access; the box only lets it cross the actor boundary.
    struct Handle: @unchecked Sendable { let session: ChatSession }

    struct Entry: Equatable, Sendable {
        let role: String
        let text: String
        init(role: String, text: String) {
            self.role = role
            self.text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    private struct Slot {
        let handle: Handle
        let transcript: [Entry]
    }

    private var slots: [String: Slot] = [:]

    /// A copy of the remembered session, when `history` is exactly its transcript.
    func continuation(key: String, history: [Entry]) async -> Handle? {
        guard let slot = slots[key], slot.transcript == history else { return nil }
        return Handle(session: await slot.handle.session.fork())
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
