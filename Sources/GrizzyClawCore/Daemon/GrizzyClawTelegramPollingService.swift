import Foundation

/// Long-polls Telegram `getUpdates` when a bot token is configured without a webhook URL.
public actor GrizzyClawTelegramPollingService {
    public static let shared = GrizzyClawTelegramPollingService()

    private var loopTask: Task<Void, Never>?
    private var offset: Int = 0
    private var executor: (any GatewaySessionSendExecuting)?

    private init() {}

    public func setExecutor(_ executor: (any GatewaySessionSendExecuting)?) {
        self.executor = executor
    }

    public func start() {
        guard loopTask == nil else { return }
        let settings = GrizzyClawTelegramConfig.load()
        guard settings.pollingEnabled, let token = settings.botToken else {
            GrizzyClawLog.info("telegram polling skipped (no token or webhook configured)")
            return
        }
        loopTask = Task {
            await self.pollLoop(token: token)
        }
        GrizzyClawLog.info("telegram long polling started")
    }

    public func stop() {
        loopTask?.cancel()
        loopTask = nil
    }

    private func pollLoop(token: String) async {
        while !Task.isCancelled {
            do {
                let updates = try await Self.fetchUpdates(token: token, offset: offset)
                for update in updates {
                    if Task.isCancelled { break }
                    offset = max(offset, update.updateId + 1)
                    await handleUpdate(update, token: token)
                }
                if updates.isEmpty {
                    try await Task.sleep(nanoseconds: 1_500_000_000)
                }
            } catch is CancellationError {
                break
            } catch {
                GrizzyClawLog.error("telegram poll error: \(error.localizedDescription)")
                try? await Task.sleep(nanoseconds: 5_000_000_000)
            }
        }
    }

    private func handleUpdate(_ update: TelegramUpdate, token: String) async {
        guard let text = update.text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
            return
        }
        guard let workspaceId = GrizzyClawTelegramConfig.inboundWorkspaceId() else {
            _ = try? await Self.sendMessage(token: token, chatId: update.chatId, text: "No workspace configured for Telegram.")
            return
        }
        guard let executor else {
            _ = try? await Self.sendMessage(token: token, chatId: update.chatId, text: "Daemon agent not ready — restart GrizzyClaw.")
            return
        }

        TelegramChatLog.append(
            TelegramChatMessage(
                messageId: update.messageId,
                chatId: update.chatId,
                username: update.username,
                text: text
            )
        )
        GrizzyClawSwarmActivityStore.appendLine("[telegram:\(update.chatId)] \(String(text.prefix(120)))")

        do {
            let reply = try await executor.handleSessionsSend(
                sessionId: workspaceId,
                userId: "telegram_\(update.chatId)",
                message: text
            )
            let outbound = reply.trimmingCharacters(in: .whitespacesAndNewlines)
            if !outbound.isEmpty {
                _ = try await Self.sendMessage(token: token, chatId: update.chatId, text: String(outbound.prefix(4000)))
            }
        } catch {
            _ = try? await Self.sendMessage(
                token: token,
                chatId: update.chatId,
                text: "Error: \(error.localizedDescription)"
            )
        }
    }

    private struct TelegramUpdate {
        let updateId: Int
        let chatId: String
        let text: String?
        let username: String?
        let messageId: Int?
    }

    private static func fetchUpdates(token: String, offset: Int) async throws -> [TelegramUpdate] {
        var comp = URLComponents(string: "https://api.telegram.org/bot\(token)/getUpdates")!
        comp.queryItems = [
            URLQueryItem(name: "offset", value: "\(offset)"),
            URLQueryItem(name: "timeout", value: "25"),
            URLQueryItem(name: "allowed_updates", value: "[\"message\"]"),
        ]
        guard let url = comp.url,
              case .allowed(let safe) = GrizzyOutboundHTTPURLPolicy.validateAgentHTTPURL(url.absoluteString)
        else { return [] }

        var request = URLRequest(url: safe)
        request.httpMethod = "GET"
        request.timeoutInterval = 35
        let (data, _) = try await URLSession.shared.data(for: request)
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              obj["ok"] as? Bool == true,
              let results = obj["result"] as? [[String: Any]]
        else { return [] }

        return results.compactMap { item in
            guard let updateId = item["update_id"] as? Int else { return nil }
            let message = item["message"] as? [String: Any] ?? item["edited_message"] as? [String: Any]
            let chatIdValue = message?["chat"] as? [String: Any]
            let chatId = chatIdString(chatIdValue?["id"])
            let text = message?["text"] as? String
            let username = chatIdValue?["username"] as? String
            let messageId = message?["message_id"] as? Int
            return TelegramUpdate(
                updateId: updateId,
                chatId: chatId,
                text: text,
                username: username,
                messageId: messageId
            )
        }
    }

    @discardableResult
    private static func sendMessage(token: String, chatId: String, text: String) async throws -> Bool {
        guard let url = URL(string: "https://api.telegram.org/bot\(token)/sendMessage"),
              case .allowed(let safe) = GrizzyOutboundHTTPURLPolicy.validateAgentHTTPURL(url.absoluteString)
        else { return false }
        var request = URLRequest(url: safe)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 30
        let payload: [String: Any] = ["chat_id": chatId, "text": text]
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)
        let (data, _) = try await URLSession.shared.data(for: request)
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
        return obj["ok"] as? Bool == true
    }

    private static func chatIdString(_ value: Any?) -> String {
        if let n = value as? Int { return String(n) }
        if let n = value as? Int64 { return String(n) }
        if let s = value as? String { return s }
        return "unknown"
    }
}
