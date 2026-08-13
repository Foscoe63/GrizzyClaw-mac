import Foundation
import GrizzyClawCore

extension ChatMessage {
    public func toPersistedTurn() -> PersistedChatTurn {
        let paths = imageAttachments.map(\.filePath)
        return PersistedChatTurn(
            role: role.rawValue,
            content: content,
            imagePaths: paths.isEmpty ? nil : paths
        )
    }

    public init(persistedTurn turn: PersistedChatTurn) {
        self.init(
            role: Role(rawValue: turn.role) ?? .user,
            content: turn.content,
            imageAttachments: (turn.imagePaths ?? []).map { ChatImageAttachment(filePath: $0) }
        )
    }
}
