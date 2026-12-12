import Foundation

/// Result of parsing a chat composer slash command.
public enum ChatSlashAction: Equatable, Sendable {
    case newChat
    case export
    case clear
    case localHelp(String)
    case toggleCompact
    case toggleStrict
    case showModel
    case setModel(String)
    case showProvider
    case setProvider(String)
    case sendMessage(String)
    case saveMemory(String)
    case saveLastAssistant
    case showMemories
    case forgetMemory(String)
    case unknown(String)
}

/// First-class slash commands (local actions + LLM prompts). `/help` does not hit the model.
public enum ChatSlashCommands {
    public static let catalog: [(cmd: String, label: String)] = [
        ("/new", "New chat"),
        ("/export", "Export conversation"),
        ("/clear", "Clear conversation"),
        ("/help", "Slash command help (local)"),
        ("/capabilities", "What can you do?"),
        ("/model", "Show or set workspace model"),
        ("/provider", "Show or set LLM provider"),
        ("/tasks", "List scheduled tasks"),
        ("/summary", "Summary of this chat"),
        ("/remember", "Remember that…"),
        ("/save", "Save to memory"),
        ("/remind", "Remind me"),
        ("/memory", "Show my memories"),
        ("/forget", "Forget that"),
        ("/schedule", "Schedule a task"),
        ("/simple", "Toggle compact UI"),
        ("/strict", "Toggle strict command approval"),
    ]

    public static let helpText = """
    Slash commands (type / in chat)
    /new  /clear — start a new conversation
    /export — export this thread
    /help — this list (does not call the model)
    /model [id] — show or set the workspace model
    /provider [id] — show or set the LLM provider (ollama, mlx, openai, …)
    /simple — toggle compact UI (`compact_mode`)
    /strict — toggle `exec_strict_mode` (approve every command)
    /memory /remember /forget /save — memory
    /summary /tasks /schedule /remind — ask the agent
    """

    public static func resolve(_ raw: String) -> ChatSlashAction {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("/") else { return .unknown(trimmed) }
        let parts = trimmed.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
        let cmd = parts.first.map { String($0).lowercased() } ?? ""
        let arg = parts.count > 1 ? String(parts[1]).trimmingCharacters(in: .whitespaces) : ""
        switch cmd {
        case "/new": return .newChat
        case "/export": return .export
        case "/clear": return .clear
        case "/help": return .localHelp(helpText)
        case "/simple": return .toggleCompact
        case "/strict": return .toggleStrict
        case "/model": return arg.isEmpty ? .showModel : .setModel(arg)
        case "/provider": return arg.isEmpty ? .showProvider : .setProvider(arg)
        case "/remember":
            if arg.isEmpty { return .localHelp("Usage: /remember I prefer dark mode") }
            return .saveMemory(arg)
        case "/save":
            return arg.isEmpty ? .saveLastAssistant : .saveMemory(arg)
        case "/memory":
            return .showMemories
        case "/forget":
            if arg.isEmpty { return .localHelp("Usage: /forget dark mode") }
            return .forgetMemory(arg)
        default:
            if let msg = promptPayload[cmd] {
                if msg.hasSuffix(" "), !arg.isEmpty {
                    return .sendMessage(msg + arg)
                }
                if !arg.isEmpty, cmd == "/remember" || cmd == "/forget" || cmd == "/remind" || cmd == "/schedule" {
                    return .sendMessage(msg + arg)
                }
                return .sendMessage(msg)
            }
            return .unknown(cmd)
        }
    }

    public static func filterCatalog(prefix: String) -> [(cmd: String, label: String)] {
        let afterSlash = prefix.hasPrefix("/") ? String(prefix.dropFirst()) : prefix
        let needle = afterSlash.trimmingCharacters(in: .whitespaces).lowercased()
        return catalog.filter { row in
            let tail = String(row.cmd.dropFirst()).lowercased()
            return needle.isEmpty || tail.hasPrefix(needle) || row.cmd.lowercased().hasPrefix("/" + needle)
        }
    }

    private static let promptPayload: [String: String] = [
        "/capabilities": "What can you do?",
        "/tasks": "List my scheduled tasks",
        "/summary": "Please provide a brief summary of our conversation so far. Keep it to a short paragraph.",
        "/remind": "Remind me ",
        "/schedule": "I want to schedule a task or reminder. ",
    ]
}
