import Foundation

public enum A2UINodeKind: String, Sendable, Equatable {
    case card
    case grid
    case table
    case list
    case metric
    case chart
    case text
    case button
    case form
    case input
    case canvas
    case row
    case column
    case checkbox
    case slider
    case tabs
    case choice
    case image
    case datetime
    case surface
    case unknown
}

public struct A2UIAction: Equatable, Sendable {
    public var id: String
    public var label: String
    public var prompt: String

    public init(id: String = UUID().uuidString, label: String, prompt: String) {
        self.id = id
        self.label = label
        self.prompt = prompt
    }
}

public struct A2UIField: Equatable, Sendable {
    public var name: String
    public var label: String
    public var placeholder: String
    public var value: String
    /// text | checkbox | slider | choice | datetime
    public var fieldKind: String
    public var choices: [String]
    public var min: Double
    public var max: Double

    public init(
        name: String,
        label: String,
        placeholder: String = "",
        value: String = "",
        fieldKind: String = "text",
        choices: [String] = [],
        min: Double = 0,
        max: Double = 1
    ) {
        self.name = name
        self.label = label
        self.placeholder = placeholder
        self.value = value
        self.fieldKind = fieldKind
        self.choices = choices
        self.min = min
        self.max = max
    }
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
    public var actions: [A2UIAction]
    public var fields: [A2UIField]
    public var dataModel: [String: String]
    public var imageURL: String?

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
        chartValues: [Double] = [],
        actions: [A2UIAction] = [],
        fields: [A2UIField] = [],
        dataModel: [String: String] = [:],
        imageURL: String? = nil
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
        self.actions = actions
        self.fields = fields
        self.dataModel = dataModel
        self.imageURL = imageURL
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
            && lhs.actions == rhs.actions
            && lhs.fields == rhs.fields
            && lhs.dataModel == rhs.dataModel
            && lhs.imageURL == rhs.imageURL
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
        let kind = A2UINodeKind(rawValue: typeRaw)
            ?? (typeRaw == "col" ? .column : nil)
            ?? .card
        let title = firstString(dict, keys: ["title", "name", "header", "label"])
        let body = firstString(dict, keys: ["body", "content", "description", "text"])
        let dataModel = stringMap(dict["dataModel"] ?? dict["data_model"])
        let imageURL = firstString(dict, keys: ["src", "url", "image", "imageUrl", "image_url"])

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
        if kind == .checkbox || kind == .slider || kind == .choice || kind == .datetime {
            let fields = parseFields([dict])
            return A2UINode(kind: kind, title: title, body: body, fields: fields, dataModel: dataModel)
        }
        if kind == .metric || dict["metrics"] != nil || (kind == .card && dict["value"] != nil && title != nil) {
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
        if kind == .form || kind == .input || dict["fields"] != nil {
            let fields = parseFields(dict["fields"] ?? dict["inputs"])
            var actions = parseActions(dict["actions"] ?? dict["buttons"])
            if actions.isEmpty {
                let submit = firstString(dict, keys: ["submit", "prompt", "action"]) ?? "Submit"
                actions = [A2UIAction(label: submit, prompt: submit)]
            }
            return A2UINode(kind: kind == .input ? .input : .form, title: title, body: body, actions: actions, fields: fields)
        }
        if kind == .button || dict["action"] != nil || (kind != .card && dict["prompt"] != nil) {
            let prompt = firstString(dict, keys: ["prompt", "action", "value", "text"]) ?? title ?? "Continue"
            let label = title ?? firstString(dict, keys: ["label"]) ?? prompt
            return A2UINode(
                kind: .button,
                title: title,
                body: body,
                actions: [A2UIAction(id: string(dict["id"]) ?? UUID().uuidString, label: label, prompt: prompt)]
            )
        }
        if kind == .surface || dict["components"] != nil {
            let kids = (dict["components"] as? [Any] ?? dict["children"] as? [Any] ?? []).compactMap { parseNode($0) }
            return A2UINode(
                kind: .surface,
                title: title,
                body: body,
                children: kids,
                actions: parseActions(dict["actions"]),
                dataModel: dataModel
            )
        }
        if kind == .image || typeRaw == "image" {
            return A2UINode(kind: .image, title: title, body: body, imageURL: imageURL)
        }
        if kind == .tabs {
            let kids = (dict["tabs"] as? [Any] ?? dict["children"] as? [Any] ?? []).compactMap { parseNode($0) }
            return A2UINode(kind: .tabs, title: title, body: body, children: kids, dataModel: dataModel)
        }
        if kind == .row || kind == .column {
            let kids = (dict["children"] as? [Any] ?? dict["items"] as? [Any] ?? []).compactMap { parseNode($0) }
            return A2UINode(kind: kind, title: title, body: body, children: kids, actions: parseActions(dict["actions"]))
        }
        if kind == .canvas {
            let kids = (dict["children"] as? [Any] ?? dict["cards"] as? [Any] ?? []).compactMap { parseNode($0) }
            let prompt = firstString(dict, keys: ["prompt", "action"]) ?? "Open this canvas"
            return A2UINode(
                kind: .canvas,
                title: title,
                body: body,
                children: kids,
                actions: [A2UIAction(label: "Open canvas", prompt: prompt)],
                dataModel: dataModel
            )
        }
        if kind == .grid || dict["children"] != nil || dict["cards"] != nil {
            let kids = (dict["children"] as? [Any] ?? dict["cards"] as? [Any] ?? []).compactMap { parseNode($0) }
            return A2UINode(kind: .grid, title: title, body: body, children: kids, actions: parseActions(dict["actions"]))
        }
        return A2UINode(
            kind: kind == .unknown ? .card : kind,
            title: title,
            body: body,
            actions: parseActions(dict["actions"] ?? dict["buttons"])
        )
    }

    private static func parseActions(_ value: Any?) -> [A2UIAction] {
        guard let arr = value as? [Any] else {
            if let dict = value as? [String: Any] {
                let label = firstString(dict, keys: ["label", "title", "name"]) ?? "Action"
                let prompt = firstString(dict, keys: ["prompt", "action", "value"]) ?? label
                return [A2UIAction(id: string(dict["id"]) ?? UUID().uuidString, label: label, prompt: prompt)]
            }
            return []
        }
        return arr.compactMap { item in
            if let s = string(item) {
                return A2UIAction(label: s, prompt: s)
            }
            guard let dict = item as? [String: Any] else { return nil }
            let label = firstString(dict, keys: ["label", "title", "name"]) ?? "Action"
            let prompt = firstString(dict, keys: ["prompt", "action", "value"]) ?? label
            return A2UIAction(id: string(dict["id"]) ?? UUID().uuidString, label: label, prompt: prompt)
        }
    }

    private static func parseFields(_ value: Any?) -> [A2UIField] {
        guard let arr = value as? [Any] else { return [] }
        return arr.compactMap { item in
            if let s = string(item) {
                return A2UIField(name: s, label: s)
            }
            guard let dict = item as? [String: Any] else { return nil }
            let name = firstString(dict, keys: ["name", "id", "key"]) ?? UUID().uuidString
            let label = firstString(dict, keys: ["label", "title"]) ?? name
            let placeholder = firstString(dict, keys: ["placeholder", "hint"]) ?? ""
            let value = firstString(dict, keys: ["value", "default"]) ?? ""
            let kind = (firstString(dict, keys: ["fieldType", "field_kind", "kind", "type"]) ?? "text").lowercased()
            let choices = stringArray(dict["choices"] ?? dict["options"])
            let min = (dict["min"] as? NSNumber)?.doubleValue ?? 0
            let max = (dict["max"] as? NSNumber)?.doubleValue ?? 1
            return A2UIField(
                name: name,
                label: label,
                placeholder: placeholder,
                value: value,
                fieldKind: kind,
                choices: choices,
                min: min,
                max: max
            )
        }
    }

    private static func stringMap(_ value: Any?) -> [String: String] {
        guard let dict = value as? [String: Any] else { return [:] }
        var out: [String: String] = [:]
        for (k, v) in dict {
            if let s = string(v) { out[k] = s }
        }
        return out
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
