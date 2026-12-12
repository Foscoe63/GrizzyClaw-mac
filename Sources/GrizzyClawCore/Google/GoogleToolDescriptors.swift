import Foundation

/// Agent tools for Gmail and Google Calendar (direct Google OAuth, same approach as GrizzyBot).
public enum GoogleToolDescriptors {
    public static let toolNames = [
        "google_status", "gmail_search", "gmail_read", "gmail_send",
        "calendar_list", "calendar_create", "calendar_delete",
    ]
    /// Tools that change the user's mailbox or calendar and need approval.
    public static let writeToolNames: Set<String> = ["gmail_send", "calendar_create", "calendar_delete"]

    private static func p(_ type: String, _ d: String) -> JSONValue {
        .object(["type": .string(type), "description": .string(d)])
    }

    private static func schema(_ props: [String: JSONValue], required: [String] = []) -> JSONValue {
        .object(["type": .string("object"), "properties": .object(props),
                 "required": .array(required.map { .string($0) })])
    }

    public static let tools: [MCPToolsDiscoveryResult.InternalTool] = [
        .init(server: "grizzyclaw", name: "google_status",
              description: "Show whether Google (Gmail/Calendar) is connected and which account.", inputSchema: schema([:])),
        .init(server: "grizzyclaw", name: "gmail_search",
              description: "Search Gmail with Gmail query syntax (in:inbox, is:unread, from:x). Empty defaults to in:inbox. Each result ends with [messageId].",
              inputSchema: schema(["query": p("string", "Gmail search query."), "max_results": p("integer", "1-25, default 8.")])),
        .init(server: "grizzyclaw", name: "gmail_read",
              description: "Read one Gmail message by `message_id` from gmail_search.",
              inputSchema: schema(["message_id": p("string", "Message id.")], required: ["message_id"])),
        .init(server: "grizzyclaw", name: "gmail_send",
              description: "Send an email (requires user approval). Provide to, subject, body; optional cc, bcc, html.",
              inputSchema: schema([
                "to": p("string", "Recipient(s), comma separated."), "cc": p("string", "Cc."), "bcc": p("string", "Bcc."),
                "subject": p("string", "Subject."), "body": p("string", "Plain-text body."), "html": p("string", "HTML body (overrides body)."),
              ], required: ["to", "subject", "body"])),
        .init(server: "grizzyclaw", name: "calendar_list",
              description: "List Google Calendar events for a time window: empty (next 30 days), `today`, `this week`, `2026-09-12`, or `2026-09-01..2026-09-30`. Each result ends with [eventId].",
              inputSchema: schema(["window": p("string", "Time window.")])),
        .init(server: "grizzyclaw", name: "calendar_create",
              description: "Create a calendar event (requires user approval). Give title plus start/end (RFC3339 or date), optional location, description, attendees, recurrence.",
              inputSchema: schema([
                "title": p("string", "Event title."), "start": p("string", "Start date/time."), "end": p("string", "End date/time."),
                "location": p("string", "Location."), "description": p("string", "Description."),
                "attendees": p("string", "Comma separated emails."), "repeat": p("string", "daily|weekly|monthly|yearly or RRULE."),
              ], required: ["title", "start"])),
        .init(server: "grizzyclaw", name: "calendar_delete",
              description: "Delete a calendar event by `event_id` from calendar_list (requires user approval).",
              inputSchema: schema(["event_id": p("string", "Event id."), "calendar_id": p("string", "Defaults to primary.")],
                                  required: ["event_id"])),
    ]
}
