import Foundation
import GrizzyClawCore

extension ChatMessage {
    public func toPersistedTurn() -> PersistedChatTurn {
        let paths = imageAttachments.map(\.filePath)
        let arts: [PersistedChatArtifact]? = artifacts.isEmpty
            ? nil
            : artifacts.map {
                PersistedChatArtifact(
                    id: $0.id.uuidString,
                    kind: $0.kind.rawValue,
                    title: $0.title,
                    language: $0.language,
                    content: $0.content,
                    filePath: $0.filePath
                )
            }
        return PersistedChatTurn(
            role: role.rawValue,
            content: content,
            imagePaths: paths.isEmpty ? nil : paths,
            reasoning: reasoningContent,
            artifacts: arts
        )
    }

    public init(persistedTurn turn: PersistedChatTurn) {
        let restoredArtifacts: [ChatArtifact] = (turn.artifacts ?? []).compactMap { persisted in
            guard let kind = ChatArtifact.Kind(rawValue: persisted.kind) else { return nil }
            return ChatArtifact(
                id: UUID(uuidString: persisted.id ?? "") ?? UUID(),
                kind: kind,
                title: persisted.title,
                language: persisted.language,
                content: persisted.content,
                filePath: persisted.filePath
            )
        }
        self.init(
            role: Role(rawValue: turn.role) ?? .user,
            content: turn.content,
            imageAttachments: (turn.imagePaths ?? []).map { ChatImageAttachment(filePath: $0) },
            reasoningContent: turn.reasoning,
            artifacts: restoredArtifacts
        )
    }
}
