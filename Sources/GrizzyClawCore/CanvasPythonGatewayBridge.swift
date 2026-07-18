import Foundation

/// Python-daemon-to-Swift bridge for canvas updates using a lightweight
/// append-only log in `~/.grizzyclaw/`, mirroring the existing sprint-style
/// Swift↔Python protocol where both can read the same disk files.
public enum CanvasPythonGatewayBridge {
    private static let relayDirectory: URL = {
        GrizzyClawPaths.userDataDirectory.appendingPathComponent("canvas_relay", isDirectory: true)
    }()

    public static func sendRelayFile(rows: [CanvasRowRelay]) throws -> URL {
        try FileManager.default.createDirectory(at: relayDirectory, withIntermediateDirectories: true)
        let url = relayDirectory.appendingPathComponent(UUID().uuidString + ".json")
        let payload: [String: Any] = [
            "rows": rows.map { [
                "id": $0.id,
                "kind": $0.kind.rawValue,
                "value": $0.value,
            ] }
        ]
        let data = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
        try data.write(to: url, options: .atomic)
        return url
    }

    public static func readRelayFiles() throws -> [[String: Any]] {
        guard FileManager.default.fileExists(atPath: relayDirectory.path) else { return [] }
        let names = try FileManager.default.contentsOfDirectory(atPath: relayDirectory.path)
        var results: [[String: Any]] = []
        for name in names where name.hasSuffix(".json") {
            let url = relayDirectory.appendingPathComponent(name)
            guard let data = try? Data(contentsOf: url),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
            results.append(obj)
        }
        return results
    }

    public static func clearRelayFiles() throws {
        guard FileManager.default.fileExists(atPath: relayDirectory.path) else { return }
        let names = try FileManager.default.contentsOfDirectory(atPath: relayDirectory.path)
        for name in names where name.hasSuffix(".json") {
            try? FileManager.default.removeItem(at: relayDirectory.appendingPathComponent(name))
        }
    }
}
