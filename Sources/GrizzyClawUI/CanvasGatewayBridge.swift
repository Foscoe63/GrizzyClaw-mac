import Foundation
import GrizzyClawCore
import SwiftUI

public struct CanvasGatewayBridge {
    public private(set) var visibleSessionId: String?
    public private(set) var canvasUpdates: [CanvasRowRelay] = []

    public init() {}

    public mutating func apply(_ message: [String: Any]) -> [CanvasRowRelay]? {
        guard let type = message["type"] as? String else { return nil }
        guard type == "canvas_update" else { return nil }

        var rows: [CanvasRowRelay] = []
        if let payload = message["rows"] as? [[String: Any]] {
            rows = payload.compactMap { row in
                guard let rawKind = row["kind"] as? String,
                      let kind = CanvasRowRelay.Kind(rawValue: rawKind),
                      let value = row["value"] as? String,
                      !value.isEmpty else { return nil }
                return CanvasRowRelay(id: row["id"] as? String ?? UUID().uuidString, kind: kind, value: value)
            }
        }

        canvasUpdates = rows
        return rows
    }
}
