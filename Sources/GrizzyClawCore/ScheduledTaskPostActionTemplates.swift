import Foundation

public struct ScheduledTaskTemplateContext: Sendable {
    public var taskName: String
    public var message: String
    public var result: String
    public var date: String

    public init(taskName: String, message: String, result: String, date: Date = Date()) {
        self.taskName = taskName
        self.message = message
        self.result = result
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        self.date = formatter.string(from: date)
    }

    public func substitute(_ text: String) -> String {
        text
            .replacingOccurrences(of: "{{result}}", with: result)
            .replacingOccurrences(of: "{{task_name}}", with: taskName)
            .replacingOccurrences(of: "{{message}}", with: message)
            .replacingOccurrences(of: "{{date}}", with: date)
    }
}

public enum ScheduledTaskPostActionTemplates {
    public static func substituteArguments(
        _ arguments: [String: JSONValue]?,
        context: ScheduledTaskTemplateContext
    ) -> [String: Any] {
        guard let arguments else { return [:] }
        return jsonObjectToAny(substituteValue(.object(arguments), context: context)) as? [String: Any] ?? [:]
    }

    private static func substituteValue(_ value: JSONValue, context: ScheduledTaskTemplateContext) -> JSONValue {
        switch value {
        case .string(let s):
            return .string(context.substitute(s))
        case .array(let items):
            return .array(items.map { substituteValue($0, context: context) })
        case .object(let dict):
            var out: [String: JSONValue] = [:]
            for (key, val) in dict {
                out[context.substitute(key)] = substituteValue(val, context: context)
            }
            return .object(out)
        case .int, .double, .bool, .null:
            return value
        }
    }

    private static func jsonObjectToAny(_ value: JSONValue) -> Any {
        switch value {
        case .object(let dict):
            return dict.mapValues { jsonObjectToAny($0) }
        case .array(let items):
            return items.map { jsonObjectToAny($0) }
        case .string(let s):
            return s
        case .int(let i):
            return i
        case .double(let d):
            return d
        case .bool(let b):
            return b
        case .null:
            return NSNull()
        }
    }
}
