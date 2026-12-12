import Foundation
import GrizzyClawCore

/// Handlers for Gmail / Calendar agent tools. Writes fail loudly and return proof (message id / event link).
public enum GrizzyClawGoogleTools {
    @MainActor
    public static func handle(tool: String, arguments a: [String: Any]) async -> String {
        let name = "grizzyclaw.\(tool)"
        func s(_ k: String) -> String { (a[k] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }
        let client = GoogleWorkspaceClient()
        do {
            switch tool {
            case "google_status":
                let c = GoogleWorkspaceClient.storedCredential()
                return ToolEnvelope.success(tool: name, result: [
                    "connected": c != nil, "email": c?.email ?? "",
                    "client_configured": GoogleWorkspaceClient.clientId != nil && GoogleWorkspaceClient.clientSecret != nil,
                ])
            case "gmail_search":
                let n = (a["max_results"] as? Int) ?? Int(s("max_results")) ?? 8
                return ToolEnvelope.success(tool: name, text: try await client.gmailSearch(query: s("query"), maxResults: n))
            case "gmail_read":
                guard !s("message_id").isEmpty else { return missing(name, "message_id") }
                return ToolEnvelope.success(tool: name, text: try await client.gmailRead(messageId: s("message_id")))
            case "gmail_send":
                var body: [String: Any] = ["to": s("to"), "body": s("body")]
                for k in ["cc", "bcc", "html"] where !s(k).isEmpty { body[k] = s(k) }
                let json = String(data: try JSONSerialization.data(withJSONObject: body), encoding: .utf8) ?? ""
                let draft = try GmailDraft.parse(title: s("subject"), body: json)
                return ToolEnvelope.success(tool: name, text: try await client.gmailSend(draft))
            case "calendar_list":
                return ToolEnvelope.success(tool: name, text: try await client.calendarList(query: s("window")))
            case "calendar_create":
                guard !s("title").isEmpty else { return missing(name, "title") }
                var body: [String: Any] = [:]
                for k in ["start", "end", "location", "description", "attendees", "repeat"] where !s(k).isEmpty { body[k] = s(k) }
                let json = String(data: try JSONSerialization.data(withJSONObject: body), encoding: .utf8) ?? "{}"
                return ToolEnvelope.success(tool: name, text: try await client.calendarCreate(title: s("title"), body: json))
            case "calendar_delete":
                guard !s("event_id").isEmpty else { return missing(name, "event_id") }
                let cal = s("calendar_id").isEmpty ? "primary" : s("calendar_id")
                return ToolEnvelope.success(tool: name, text: "deleted " + (try await client.calendarDelete(eventId: s("event_id"), calendarId: cal)))
            default:
                return ToolEnvelope.failure(tool: name, kind: "unknown_tool", message: "Unknown tool.")
            }
        } catch {
            return ToolEnvelope.failure(tool: name, kind: "google_error", message: error.localizedDescription)
        }
    }

    private static func missing(_ tool: String, _ field: String) -> String {
        ToolEnvelope.failure(tool: tool, kind: "invalid_args", message: "Missing required argument `\(field)`.", field: field)
    }
}
