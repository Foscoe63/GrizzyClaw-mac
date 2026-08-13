import Foundation

public struct TelegramChatMessage: Codable, Sendable, Equatable {
    public var messageId: Int?
    public var chatId: String
    public var username: String?
    public var text: String
    public var date: TimeInterval

    public init(
        messageId: Int? = nil,
        chatId: String,
        username: String? = nil,
        text: String,
        date: TimeInterval = Date().timeIntervalSince1970
    ) {
        self.messageId = messageId
        self.chatId = chatId
        self.username = username
        self.text = text
        self.date = date
    }
}

/// Local log of Telegram chats (polling + tool history). Not a Telegram server-side transcript.
public enum TelegramChatLog {
    private static let lock = NSLock()

    public static func append(
        _ message: TelegramChatMessage,
        url: URL = GrizzyClawPaths.telegramChatLogJSON
    ) {
        lock.lock()
        defer { lock.unlock() }
        var all = loadUnlocked(url: url)
        all.append(message)
        if all.count > 2000 {
            all = Array(all.suffix(2000))
        }
        saveUnlocked(all, url: url)
    }

    public static func history(
        chatId: String,
        limit: Int = 40,
        url: URL = GrizzyClawPaths.telegramChatLogJSON
    ) -> [TelegramChatMessage] {
        lock.lock()
        defer { lock.unlock() }
        return Array(
            loadUnlocked(url: url)
                .filter { $0.chatId == chatId }
                .suffix(max(1, limit))
        )
    }

    public static func listChats(url: URL = GrizzyClawPaths.telegramChatLogJSON) -> [String] {
        lock.lock()
        defer { lock.unlock() }
        var seen = Set<String>()
        var out: [String] = []
        for msg in loadUnlocked(url: url).reversed() {
            if seen.insert(msg.chatId).inserted {
                out.append(msg.chatId)
            }
        }
        return out
    }

    public static func load(url: URL = GrizzyClawPaths.telegramChatLogJSON) -> [TelegramChatMessage] {
        lock.lock()
        defer { lock.unlock() }
        return loadUnlocked(url: url)
    }

    private static func loadUnlocked(url: URL) -> [TelegramChatMessage] {
        guard FileManager.default.fileExists(atPath: url.path),
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([TelegramChatMessage].self, from: data)
        else { return [] }
        return decoded
    }

    private static func saveUnlocked(_ messages: [TelegramChatMessage], url: URL) {
        _ = try? GrizzyClawPaths.ensureUserDataDirectoryExists()
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        guard let data = try? enc.encode(messages) else { return }
        try? data.write(to: url, options: .atomic)
    }
}
