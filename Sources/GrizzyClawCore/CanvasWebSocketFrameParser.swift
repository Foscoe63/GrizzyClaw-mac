import Foundation

/// Canvas-specific JSON payloads over WebSocket frames in the native gateway.
public enum CanvasWebSocketFrameParser: Sendable {
    public static func parseCanvasUpdate(from text: String) -> [CanvasRowRelay]? {
        guard let data = text.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }

        let type = obj["type"] as? String ?? ""
        guard type == "canvas_update" else { return nil }

        guard let rows = obj["rows"] as? [[String: Any]] else { return nil }
        return rows.compactMap { raw in
            guard let rawKind = raw["kind"] as? String,
                  let kind = CanvasRowRelay.Kind(rawValue: rawKind),
                  let value = raw["value"] as? String,
                  !value.isEmpty else { return nil }
            return CanvasRowRelay(id: raw["id"] as? String ?? UUID().uuidString, kind: kind, value: value)
        }
    }

    public static func encodeCanvasRows(_ rows: [CanvasRowRelay]) -> String? {
        let payload: [String: Any] = [
            "type": "canvas_update",
            "rows": rows.map { [
                "id": $0.id,
                "kind": $0.kind.rawValue,
                "value": $0.value,
            ] }
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload) else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
