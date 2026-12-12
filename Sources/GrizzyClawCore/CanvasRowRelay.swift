import Foundation

/// Canvas row relay shared by the WebSocket canvas protocol and local bridge.
public struct CanvasRowRelay: Sendable, Equatable {
    public enum Kind: String, Codable, Sendable {
        case image = "image"
        case a2ui = "a2ui"
    }

    public let id: String
    public let kind: Kind
    public let value: String

    public init(id: String = UUID().uuidString, kind: Kind, value: String) {
        self.id = id
        self.kind = kind
        self.value = value
    }
}

public enum CanvasUpdatePayload: Sendable {
    case rows([CanvasRowRelay])
    case error(String)
}
