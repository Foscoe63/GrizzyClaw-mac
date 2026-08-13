import Foundation
import GrizzyClawCore

enum OsaurusTelegramBuiltinTools {
    static func result(tool: String, arguments: [String: Any]) async -> String {
        let composite = "osaurus.telegram.\(tool)"
        switch tool {
        case "health":
            return await callTelegram(
                composite: composite, token: token(arguments), method: "getMe", query: [:]
            )
        case "telegram_send":
            let chat =
                OsaurusBuiltinToolArguments.string(from: arguments, keys: ["chat_id", "chat", "to"])
                ?? ""
            let text =
                OsaurusBuiltinToolArguments.string(from: arguments, keys: ["text", "message", "body"])
                ?? ""
            guard !chat.isEmpty, !text.isEmpty else {
                return ToolEnvelope.failure(
                    tool: composite,
                    kind: "invalid_args",
                    message: "Provide `chat_id` and `text`.",
                    field: "chat_id"
                )
            }
            var q: [String: String] = ["chat_id": chat, "text": text]
            if let mode = OsaurusBuiltinToolArguments.string(from: arguments, keys: ["parse_mode"]) {
                q["parse_mode"] = mode
            }
            return await callTelegram(
                composite: composite, token: token(arguments), method: "sendMessage", query: q
            )
        case "telegram_list_chats":
            let logged = TelegramChatLog.listChats()
            if !logged.isEmpty {
                return ToolEnvelope.success(
                    tool: composite,
                    result: ["chats": logged, "source": "local_log"]
                )
            }
            return await callTelegram(
                composite: composite, token: token(arguments), method: "getUpdates", query: [:]
            )
        case "telegram_get_chat_history":
            let chat =
                OsaurusBuiltinToolArguments.string(from: arguments, keys: ["chat_id", "chat"])
                ?? ""
            guard !chat.isEmpty else {
                return ToolEnvelope.failure(
                    tool: composite,
                    kind: "invalid_args",
                    message: "Provide `chat_id`.",
                    field: "chat_id"
                )
            }
            let rows = TelegramChatLog.history(chatId: chat)
            let payload: [[String: Any]] = rows.map { msg in
                var row: [String: Any] = [
                    "chat_id": msg.chatId,
                    "username": msg.username ?? "",
                    "text": msg.text,
                    "date": msg.date,
                ]
                if let mid = msg.messageId { row["message_id"] = mid }
                return row
            }
            return ToolEnvelope.success(tool: composite, result: ["chat_id": chat, "messages": payload])
        case "telegram_set_reaction":
            let chat =
                OsaurusBuiltinToolArguments.string(from: arguments, keys: ["chat_id", "chat"])
                ?? ""
            let messageId =
                OsaurusBuiltinToolArguments.string(from: arguments, keys: ["message_id", "message"])
                ?? ""
            let emoji =
                OsaurusBuiltinToolArguments.string(from: arguments, keys: ["emoji", "reaction"])
                ?? ""
            guard !chat.isEmpty, !messageId.isEmpty else {
                return ToolEnvelope.failure(
                    tool: composite,
                    kind: "invalid_args",
                    message: "Provide `chat_id` and `message_id`. Omit `emoji` to clear the reaction.",
                    field: "message_id"
                )
            }
            var q: [String: String] = ["chat_id": chat, "message_id": messageId]
            if emoji.isEmpty {
                q["reaction"] = "[]"
            } else {
                q["reaction"] = "[{\"type\":\"emoji\",\"emoji\":\"\(emoji)\"}]"
            }
            return await callTelegram(
                composite: composite, token: token(arguments), method: "setMessageReaction", query: q
            )
        case "telegram_send_file":
            let chat =
                OsaurusBuiltinToolArguments.string(from: arguments, keys: ["chat_id", "chat", "to"])
                ?? ""
            let path =
                OsaurusBuiltinToolArguments.string(from: arguments, keys: ["path", "file", "file_path"])
                ?? ""
            guard !chat.isEmpty, !path.isEmpty else {
                return ToolEnvelope.failure(
                    tool: composite,
                    kind: "invalid_args",
                    message: "Provide `chat_id` and `path`.",
                    field: "path"
                )
            }
            return await sendFile(
                composite: composite,
                token: token(arguments),
                chatId: chat,
                filePath: path
            )
        case "webhook":
            return ToolEnvelope.failure(
                tool: composite,
                kind: "not_available_builtin",
                message: "Configure telegram_webhook_url in Preferences. Long polling is used when webhook is empty.",
                retryable: false
            )
        default:
            return ToolEnvelope.failure(
                tool: composite,
                kind: "unknown_tool",
                message: "Unknown osaurus.telegram tool `\(tool)`."
            )
        }
    }

    private static func token(_ arguments: [String: Any]) -> String? {
        if let t = OsaurusBuiltinToolArguments.string(from: arguments, keys: ["token", "bot_token"]),
            !t.isEmpty
        {
            return t
        }
        if let env = ProcessInfo.processInfo.environment["GRIZZY_TELEGRAM_BOT_TOKEN"], !env.isEmpty {
            return env
        }
        return GrizzyClawTelegramConfig.load().botToken
    }

    private static func callTelegram(
        composite: String,
        token: String?,
        method: String,
        query: [String: String]
    ) async -> String {
        guard let token, !token.isEmpty else {
            return ToolEnvelope.failure(
                tool: composite,
                kind: "missing_secret",
                message:
                    "Set `token` in the tool arguments, GRIZZY_TELEGRAM_BOT_TOKEN, or Preferences → Telegram.",
                field: "token",
                retryable: false
            )
        }
        var comp = URLComponents(string: "https://api.telegram.org/bot\(token)/\(method)")!
        if !query.isEmpty {
            comp.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        guard let url = comp.url else {
            return ToolEnvelope.failure(tool: composite, kind: "invalid_url", message: "Bad Telegram URL.")
        }
        guard case .allowed(let safe) = GrizzyOutboundHTTPURLPolicy.validateAgentHTTPURL(url.absoluteString)
        else {
            return ToolEnvelope.failure(tool: composite, kind: "invalid_url", message: "Bad Telegram URL.")
        }
        do {
            let res = try await OsaurusBuiltinHTTPClient.perform(
                url: safe,
                method: "GET",
                headers: [:],
                body: nil,
                maxBodyBytes: 2 * 1024 * 1024
            )
            let text = String(data: res.body, encoding: .utf8) ?? ""
            return ToolEnvelope.success(
                tool: composite,
                result: ["status": res.status, "body": text]
            )
        } catch {
            return ToolEnvelope.fromError(error, tool: composite)
        }
    }

    private static func sendFile(
        composite: String,
        token: String?,
        chatId: String,
        filePath: String
    ) async -> String {
        guard let token, !token.isEmpty else {
            return ToolEnvelope.failure(
                tool: composite,
                kind: "missing_secret",
                message: "Telegram bot token is not configured.",
                field: "token",
                retryable: false
            )
        }
        let expanded = (filePath as NSString).expandingTildeInPath
        let fileURL = URL(fileURLWithPath: expanded)
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return ToolEnvelope.failure(
                tool: composite,
                kind: "not_found",
                message: "File not found: \(expanded)",
                field: "path"
            )
        }
        let ext = fileURL.pathExtension.lowercased()
        let isPhoto = ["jpg", "jpeg", "png", "gif", "webp"].contains(ext)
        let method = isPhoto ? "sendPhoto" : "sendDocument"
        let field = isPhoto ? "photo" : "document"
        guard let url = URL(string: "https://api.telegram.org/bot\(token)/\(method)"),
              case .allowed(let safe) = GrizzyOutboundHTTPURLPolicy.validateAgentHTTPURL(url.absoluteString)
        else {
            return ToolEnvelope.failure(tool: composite, kind: "invalid_url", message: "Bad Telegram URL.")
        }
        let boundary = "Boundary-\(UUID().uuidString)"
        var req = URLRequest(url: safe)
        req.httpMethod = "POST"
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        var body = Data()
        func append(_ s: String) { body.append(Data(s.utf8)) }
        append("--\(boundary)\r\nContent-Disposition: form-data; name=\"chat_id\"\r\n\r\n\(chatId)\r\n")
        let filename = fileURL.lastPathComponent
        append("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(field)\"; filename=\"\(filename)\"\r\nContent-Type: application/octet-stream\r\n\r\n")
        if let fileData = try? Data(contentsOf: fileURL) {
            body.append(fileData)
        }
        append("\r\n--\(boundary)--\r\n")
        req.httpBody = body
        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let text = String(data: data, encoding: .utf8) ?? ""
            return ToolEnvelope.success(tool: composite, result: ["status": status, "body": text])
        } catch {
            return ToolEnvelope.fromError(error, tool: composite)
        }
    }
}
