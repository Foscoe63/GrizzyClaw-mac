import Foundation

public enum A2UINodeKind: String, Sendable, Equatable {
    case card
    case grid
    case table
    case list
    case metric
    case chart
    case text
    case unknown
}

public struct A2UINode: Identifiable, Equatable, Sendable {
    public var id: String
    public var kind: A2UINodeKind
    public var title: String?
    public var body: String?
    public var children: [A2UINode]
    public var columns: [String]
    public var rows: [[String]]
    public var items: [String]
    public var metrics: [(label: String, value: String)]
    public var chartValues: [Double]

    public init(
        id: String = UUID().uuidString,
        kind: A2UINodeKind,
        title: String? = nil,
        body: String? = nil,
        children: [A2UINode] = [],
        columns: [String] = [],
        rows: [[String]] = [],
        items: [String] = [],
        metrics: [(label: String, value: String)] = [],
        chartValues: [Double] = []
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.body = body
        self.children = children
        self.columns = columns
        self.rows = rows
        self.items = items
        self.metrics = metrics
        self.chartValues = chartValues
    }

    public static func == (lhs: A2UINode, rhs: A2UINode) -> Bool {
        lhs.id == rhs.id
            && lhs.kind == rhs.kind
            && lhs.title == rhs.title
            && lhs.body == rhs.body
            && lhs.children == rhs.children
            && lhs.columns == rhs.columns
            && lhs.rows == rhs.rows
            && lhs.items == rhs.items
            && lhs.metrics.map(\.label) == rhs.metrics.map(\.label)
            && lhs.metrics.map(\.value) == rhs.metrics.map(\.value)
            && lhs.chartValues == rhs.chartValues
    }
}

public enum A2UIDocument {
    public static func parse(_ json: String) -> [A2UINode] {
        guard let data = json.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data)
        else { return [] }
        if let arr = obj as? [Any] {
            return arr.compactMap { parseNode($0) }
        }
        if let node = parseNode(obj) {
            if node.kind == .grid { return [node] }
            return [node]
        }
        return []
    }

    public static func parseNode(_ value: Any) -> A2UINode? {
        if let s = value as? String {
            return A2UINode(kind: .text, body: s)
        }
        guard let dict = value as? [String: Any] else { return nil }
        let typeRaw = (string(dict["type"]) ?? string(dict["kind"]) ?? "card").lowercased()
        let kind = A2UINodeKind(rawValue: typeRaw) ?? .card
        let title = firstString(dict, keys: ["title", "name", "header", "label"])
        let body = firstString(dict, keys: ["body", "content", "description", "text"])

        if kind == .table || dict["rows"] != nil || dict["columns"] != nil {
            let columns = stringArray(dict["columns"])
            let rows = tableRows(dict["rows"])
            return A2UINode(kind: .table, title: title, body: body, columns: columns, rows: rows)
        }
        if kind == .list || dict["items"] is [Any] {
            return A2UINode(kind: .list, title: title, body: body, items: stringArray(dict["items"]))
        }
        if kind == .chart || dict["values"] != nil || dict["series"] != nil {
            return A2UINode(kind: .chart, title: title, body: body, chartValues: numberArray(dict["values"] ?? dict["series"]))
        }
        if kind == .metric || dict["metrics"] != nil || dict["value"] != nil && title != nil {
            var metrics: [(String, String)] = []
            if let m = dict["metrics"] as? [[String: Any]] {
                for row in m {
                    let label = firstString(row, keys: ["label", "name", "title"]) ?? ""
                    let value = firstString(row, keys: ["value", "text"]) ?? ""
                    if !label.isEmpty || !value.isEmpty { metrics.append((label, value)) }
                }
            } else if let value = firstString(dict, keys: ["value", "amount"]) {
                metrics.append((title ?? "Value", value))
            }
            return A2UINode(kind: .metric, title: title, body: body, metrics: metrics)
        }
        if kind == .grid || dict["children"] != nil || dict["cards"] != nil {
            let kids = (dict["children"] as? [Any] ?? dict["cards"] as? [Any] ?? []).compactMap { parseNode($0) }
            return A2UINode(kind: .grid, title: title, body: body, children: kids)
        }
        return A2UINode(kind: kind == .unknown ? .card : kind, title: title, body: body)
    }

    private static func firstString(_ dict: [String: Any], keys: [String]) -> String? {
        for k in keys {
            if let s = string(dict[k]) { return s }
        }
        return nil
    }

    private static func string(_ value: Any?) -> String? {
        if let s = value as? String {
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty ? nil : t
        }
        if let n = value as? NSNumber { return n.stringValue }
        return nil
    }

    private static func stringArray(_ value: Any?) -> [String] {
        if let arr = value as? [Any] {
            return arr.compactMap { string($0) }
        }
        return []
    }

    private static func numberArray(_ value: Any?) -> [Double] {
        guard let arr = value as? [Any] else { return [] }
        return arr.compactMap { item -> Double? in
            if let d = item as? Double { return d }
            if let n = item as? NSNumber { return n.doubleValue }
            if let s = item as? String { return Double(s) }
            if let dict = item as? [String: Any], let v = dict["value"] as? NSNumber { return v.doubleValue }
            return nil
        }
    }

    private static func tableRows(_ value: Any?) -> [[String]] {
        guard let arr = value as? [Any] else { return [] }
        return arr.compactMap { row -> [String]? in
            if let cells = row as? [Any] {
                return cells.map { string($0) ?? "" }
            }
            if let dict = row as? [String: Any] {
                return dict.keys.sorted().compactMap { string(dict[$0]) }
            }
            return nil
        }
    }
}
