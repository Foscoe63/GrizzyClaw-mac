import Foundation

public enum GoogleWorkspaceError: Error, LocalizedError, Sendable {
    case notConnected
    case rejected(String)

    public var errorDescription: String? {
        switch self {
        case .notConnected:
            return "Google is not connected. Ask the user to add their Client ID/Secret and sign in under Preferences → Google."
        case .rejected(let s): return s
        }
    }
}

/// Gmail + Google Calendar over the REST APIs, using the OAuth credential
/// stored in the Keychain. Mirrors GrizzyBot's direct-Google path (no Composio).
public struct GoogleWorkspaceClient: Sendable {
    public init() {}

    public static let slugs = ["gmail", "google-calendar"]
    public static var requiredScopes: [String] { GoogleOAuth.scopes(for: slugs) }

    // MARK: - Credentials

    public static var clientId: String? { GrizzyClawKeychain.string(for: .googleOAuthClientId) }
    public static var clientSecret: String? { GrizzyClawKeychain.string(for: .googleOAuthClientSecret) }

    public static func storedCredential() -> GoogleOAuthCredential? {
        GoogleOAuth.decodeCredential(GrizzyClawKeychain.string(for: .googleOAuthCredential))
    }

    public static var isConnected: Bool { storedCredential() != nil }

    /// Stores (or, with `nil`, deletes) the credential. Returns false when the Keychain write failed.
    @discardableResult
    public static func saveCredential(_ c: GoogleOAuthCredential?) -> Bool {
        guard let c else { return GrizzyClawKeychain.setString(nil, for: .googleOAuthCredential) }
        guard let encoded = GoogleOAuth.encodeCredential(c) else { return false }
        return GrizzyClawKeychain.setString(encoded, for: .googleOAuthCredential)
    }

    public static func signIn(
        oauth: GoogleOAuthConnecting = GoogleOAuthClient(), scopes: [String] = requiredScopes
    ) async throws -> GoogleOAuthCredential {
        guard let id = clientId, let secret = clientSecret else { throw GoogleOAuthError.missingCredentials }
        var c = try await oauth.authorize(clientId: id, clientSecret: secret, scopes: scopes)
        if c.email == nil { c.email = try? await oauth.fetchEmail(accessToken: c.access) }
        guard saveCredential(c), storedCredential() != nil else {
            GrizzyClawLog.error("Google sign-in succeeded but the credential could not be saved to the Keychain")
            throw GoogleWorkspaceError.rejected(
                "Signed in with Google, but the sign-in could not be saved to the Keychain, so Gmail and Calendar will not work. Try signing in again; if it repeats, allow GrizzyClaw access to its Keychain items.")
        }
        return c
    }

    public static func signOut(oauth: GoogleOAuthConnecting = GoogleOAuthClient()) async {
        if let c = storedCredential() { await oauth.revoke(token: c.refresh.isEmpty ? c.access : c.refresh) }
        saveCredential(nil)
    }

    /// A valid access token, refreshing (and persisting) when within a minute of expiry.
    func accessToken(oauth: GoogleOAuthConnecting = GoogleOAuthClient()) async throws -> String {
        guard var c = Self.storedCredential() else { throw GoogleWorkspaceError.notConnected }
        if Date().timeIntervalSince1970 >= c.expires - 60 {
            guard let id = Self.clientId, let secret = Self.clientSecret else { throw GoogleWorkspaceError.notConnected }
            c = try await oauth.refresh(c, clientId: id, clientSecret: secret)
            Self.saveCredential(c)
        }
        return c.access
    }

    // MARK: - Gmail

    public func gmailSearch(query: String, maxResults: Int = 8) async throws -> String {
        let token = try await accessToken()
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "in:inbox" : query
        let n = min(max(1, maxResults), 25)
        let json = try await get("https://gmail.googleapis.com/gmail/v1/users/me/messages?q=\(enc(q))&maxResults=\(n)", token)
        let messages = (json["messages"] as? [[String: Any]]) ?? []
        if messages.isEmpty { return "No Gmail messages for \(q)." }
        var lines: [String] = []
        for m in messages.prefix(n) {
            guard let id = m["id"] as? String else { continue }
            let d = try await get("https://gmail.googleapis.com/gmail/v1/users/me/messages/\(id)?format=metadata&metadataHeaders=Subject&metadataHeaders=From&metadataHeaders=Date", token)
            let headers = ((d["payload"] as? [String: Any])?["headers"] as? [[String: Any]]) ?? []
            func h(_ name: String) -> String {
                headers.first { ($0["name"] as? String)?.lowercased() == name.lowercased() }?["value"] as? String ?? ""
            }
            let subject = h("Subject")
            lines.append("• \(subject.isEmpty ? id : subject) — \(h("From")) \(h("Date")) [\(id)]")
        }
        return lines.joined(separator: "\n")
    }

    public func gmailRead(messageId: String) async throws -> String {
        let token = try await accessToken()
        let d = try await get("https://gmail.googleapis.com/gmail/v1/users/me/messages/\(enc(messageId))?format=full", token)
        let payload = d["payload"] as? [String: Any] ?? [:]
        let headers = (payload["headers"] as? [[String: Any]]) ?? []
        func h(_ name: String) -> String {
            headers.first { ($0["name"] as? String)?.lowercased() == name.lowercased() }?["value"] as? String ?? ""
        }
        let body = Self.plainText(from: payload) ?? (d["snippet"] as? String) ?? ""
        return "From: \(h("From"))\nTo: \(h("To"))\nSubject: \(h("Subject"))\nDate: \(h("Date"))\n\n\(String(body.prefix(8000)))"
    }

    static func plainText(from part: [String: Any]) -> String? {
        if (part["mimeType"] as? String) == "text/plain",
           let raw = (part["body"] as? [String: Any])?["data"] as? String,
           let data = Data(base64URL: raw) {
            return String(data: data, encoding: .utf8)
        }
        for child in (part["parts"] as? [[String: Any]]) ?? [] {
            if let t = plainText(from: child) { return t }
        }
        return nil
    }

    public func gmailSend(_ draft: GmailDraft) async throws -> String {
        let token = try await accessToken()
        let json = try await post("https://gmail.googleapis.com/gmail/v1/users/me/messages/send", token, ["raw": draft.rawMessage()])
        guard let id = json["id"] as? String else {
            throw GoogleWorkspaceError.rejected("Gmail returned no message id, so nothing was sent.")
        }
        return "sent to \(draft.to.joined(separator: ", ")) (\(id))"
    }

    // MARK: - Calendar

    public func calendarList(query: String) async throws -> String {
        let token = try await accessToken()
        var request = CalendarReadQueryParser.parse(query)
        if request.calendarId != "primary", !request.calendarId.contains("@") {
            request.calendarId = try await resolveCalendarId(request.calendarId, token)
        }
        let json = try await get(request.url(), token)
        let items = (json["items"] as? [[String: Any]]) ?? []
        if items.isEmpty { return "No Calendar events for \(request.describedAs)." }
        return items.prefix(request.maxResults).map { item in
            let summary = item["summary"] as? String ?? "(no title)"
            let start = ((item["start"] as? [String: Any])?["dateTime"] as? String)
                ?? ((item["start"] as? [String: Any])?["date"] as? String) ?? ""
            let id = (item["id"] as? String).map { " [\($0)]" } ?? ""
            return "• \(summary) — \(start)\(id)"
        }.joined(separator: "\n")
    }

    public func calendarCreate(title: String, body: String) async throws -> String {
        let token = try await accessToken()
        let draft = try CalendarEventDraft.parse(title: title, body: body)
        let json = try await post(
            "https://www.googleapis.com/calendar/v3/calendars/\(enc(draft.calendarId))/events", token, draft.googleBody())
        guard let id = json["id"] as? String else {
            throw GoogleWorkspaceError.rejected("Google returned no event id, so the event was not created.")
        }
        return (json["htmlLink"] as? String) ?? id
    }

    public func calendarDelete(eventId: String, calendarId: String = "primary") async throws -> String {
        let token = try await accessToken()
        var req = URLRequest(
            url: URL(string: "https://www.googleapis.com/calendar/v3/calendars/\(enc(calendarId))/events/\(enc(eventId))")!,
            timeoutInterval: 20)
        req.httpMethod = "DELETE"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) || status == 410 else {
            throw GoogleWorkspaceError.rejected(Self.apiErrorMessage(status: status, body: data))
        }
        return eventId
    }

    private func resolveCalendarId(_ name: String, _ token: String) async throws -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "primary" }
        let json = try await get("https://www.googleapis.com/calendar/v3/users/me/calendarList?maxResults=250", token)
        let items = (json["items"] as? [[String: Any]]) ?? []
        for item in items {
            let summary = (item["summary"] as? String) ?? ""
            let id = (item["id"] as? String) ?? ""
            if summary.compare(trimmed, options: .caseInsensitive) == .orderedSame
                || id.compare(trimmed, options: .caseInsensitive) == .orderedSame { return id }
        }
        let names = items.compactMap { $0["summary"] as? String }.prefix(10).joined(separator: ", ")
        throw GoogleWorkspaceError.rejected("No calendar named \(trimmed). Available: \(names).")
    }

    // MARK: - HTTP

    private func enc(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: CharacterSet.urlQueryAllowed.subtracting(CharacterSet(charactersIn: "&+=#"))) ?? s
    }

    private func get(_ url: String, _ token: String) async throws -> [String: Any] {
        guard let u = URL(string: url) else { throw GoogleWorkspaceError.rejected("bad url") }
        var r = URLRequest(url: u, timeoutInterval: 20)
        r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        return try await send(r)
    }

    private func post(_ url: String, _ token: String, _ body: [String: Any]) async throws -> [String: Any] {
        guard let u = URL(string: url) else { throw GoogleWorkspaceError.rejected("bad url") }
        var r = URLRequest(url: u, timeoutInterval: 20)
        r.httpMethod = "POST"
        r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = try JSONSerialization.data(withJSONObject: body)
        return try await send(r)
    }

    private func send(_ r: URLRequest) async throws -> [String: Any] {
        let (data, response) = try await URLSession.shared.data(for: r)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            throw GoogleWorkspaceError.rejected(Self.apiErrorMessage(status: status, body: data))
        }
        return (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
    }

    static func apiErrorMessage(status: Int, body: Data) -> String {
        let json = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any]
        let error = json?["error"] as? [String: Any]
        let message = (error?["message"] as? String) ?? (json?["error_description"] as? String)
            ?? String(data: body, encoding: .utf8) ?? ""
        let hint: String
        switch status {
        case 401: hint = "Google sign-in expired — sign in again under Preferences → Google."
        case 403 where message.localizedCaseInsensitiveContains("has not been used")
            || message.localizedCaseInsensitiveContains("is disabled"):
            hint = "That API is not enabled for your Google Cloud project — enable it in the Cloud Console, wait ~30s, retry."
        case 403 where message.localizedCaseInsensitiveContains("scope"):
            hint = "Missing scope — sign in again to re-consent."
        case 403: hint = "Access denied by Google."
        case 429: hint = "Rate limited — wait and retry."
        default: hint = ""
        }
        let detail = message.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return "HTTP \(status)" + (hint.isEmpty ? "" : " \(hint)") + (detail.isEmpty ? "" : ": \(detail.prefix(300))")
    }
}

extension Data {
    init?(base64URL raw: String) {
        var s = raw.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while s.count % 4 != 0 { s += "=" }
        self.init(base64Encoded: s)
    }
}
