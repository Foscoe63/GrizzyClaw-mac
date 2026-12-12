import Foundation

/// Bundled Orchestrator help topics (`grizzyclaw.help`). Always answer GrizzyClaw
/// product questions from these texts rather than model memory.
public enum OrchestratorHelpCatalog {
    public struct Topic: Sendable, Equatable {
        public let id: String
        public let title: String
        public let summary: String
        public let body: String
    }

    public static let topics: [Topic] = [
        Topic(
            id: "orchestrator",
            title: "The Orchestrator",
            summary: "Built-in agent that configures GrizzyClaw and delegates work.",
            body: """
            You are talking to GrizzyClaw's Orchestrator — the built-in agent.

            Two jobs:
            1. Configure and explain GrizzyClaw. Inspect live state with `grizzyclaw.inspect` and change settings with `grizzyclaw.config` (plan, then apply after the user approves).
            2. Delegate work. Spawn specialist workspaces (and allowed models) with `spawn_subagent`, then summarize their compact results.

            Hands-on filesystem, browser, and shell work belongs on a specialist workspace. Prefer spawning one from the allow-list over doing that work yourself when a fitting specialist exists.

            Configure identity, generation, spawn pool, and RAM safety in Preferences → Orchestrator.
            """
        ),
        Topic(
            id: "chat",
            title: "Chat",
            summary: "Main chat, models, tools, and transcripts.",
            body: """
            Chat runs natively in GrizzyClaw. Pick a workspace (agent) in the sidebar; the composer uses that workspace's model, tools, and system prompt.

            The Orchestrator persona and inspect/config tools are always available. Workspace system prompts still apply for specialists.

            Tools: MCP servers (Preferences → MCP Servers), built-in grizzyclaw tools (scheduler, spawn, memory), and bundled Osaurus plugin tools. Tool calls need user approval when the policy says Ask.

            New Chat archives the current transcript. History lives under the data folder sessions directory.
            """
        ),
        Topic(
            id: "workspaces",
            title: "Workspaces",
            summary: "Custom agents with their own prompts, models, and swarm roles.",
            body: """
            Workspaces are GrizzyClaw's custom agents. Each has a name, icon, system prompt, LLM provider/model, skills, and optional swarm/sub-agent settings.

            Create or edit them in Workspaces. New workspaces join the Orchestrator spawn pool automatically; remove one in Preferences → Orchestrator if it should not be spawnable.

            Filesystem work: pick a specialist workspace, then use its MCP/file tools. The Orchestrator can also spawn that workspace as a sub-agent.
            """
        ),
        Topic(
            id: "delegation",
            title: "Delegation and sub-agents",
            summary: "Spawn specialists in parallel within budgets.",
            body: """
            `spawn_subagent` starts a background run. Pass `prompt` (required) and optionally `title`, `mode` (chat|work), `target_workspace` (id or name from the allow-list), and `wait` (true to block until the child finishes).

            The spawn pool, permission (Ask / Deny / Always Allow), child budgets, and RAM-safety preflight live in Preferences → Orchestrator → Delegation.

            Local handoff (default on): when the main chat model is on-device MLX, GrizzyClaw budgets RAM before starting a local child. Coexistence is experimental and off by default.

            Watch runs in Chat → Multi-Agent or More → Sub-agents.
            """
        ),
        Topic(
            id: "scheduler",
            title: "Scheduler",
            summary: "Recurring tasks in GrizzyClaw, not system crontab.",
            body: """
            Use `grizzyclaw.create_scheduled_task` / `update_scheduled_task` / `delete_scheduled_task` / `list_scheduled_tasks` / `run_scheduled_task`.

            Cron is the Mac's local time zone (five fields). Never create launchd plists or crontab entries for user jobs.

            Tasks are stored in scheduled_tasks.json and shown in the Scheduler window.
            """
        ),
        Topic(
            id: "mcp",
            title: "MCP servers",
            summary: "External tools the agent can call.",
            body: """
            MCP servers are configured in Preferences → MCP Servers (grizzyclaw.json). Enable/disable per server. HTTP(S) and stdio transports are supported on Mac.

            Built-in `grizzyclaw.*` tools are always merged with discovered MCP tools. For web search prefer the bundled Air/search tools when listed.

            Inspect live servers with `grizzyclaw.inspect` action list scope mcp.
            """
        ),
        Topic(
            id: "skills",
            title: "ClawHub skills",
            summary: "Installed SKILL.md bundles that extend the agent.",
            body: """
            Skills live in the data folder skills directory and the ClawHub marketplace (Preferences → ClawHub). Enable per workspace or globally via enabled_skills.

            List installed skills with `grizzyclaw.list_installed_skills` or inspect scope skills.
            """
        ),
        Topic(
            id: "settings",
            title: "Settings and declarative config",
            summary: "What the Orchestrator can change vs the Settings UI.",
            body: """
            `grizzyclaw.config` can plan or apply a small YAML document of allow-listed keys (theme, provider, generation, memory, daemon auto-start, Orchestrator identity). Secrets (API keys, JWT, gateway tokens) never go through this tool — point the user at Preferences → LLM Providers or Security.

            Workflow: inspect or help → compose YAML → action plan (dry run) for big/destructive changes → action apply. Apply is the only action that writes. A separate one-tap approval gates apply.

            Document keys: \(OrchestratorConfigPatch.allowedKeySummary). Nested `orchestrator:` writes identity/generation to orchestrator.json.
            """
        ),
        Topic(
            id: "memory",
            title: "Memory",
            summary: "Facts, transcripts, and optional embeddings.",
            body: """
            GrizzyClaw remembers conversation facts. Semantic search uses embedding_model when set (Preferences → General). Otherwise keyword search is used.

            Built-in tools: memory_search_working, memory_search_conversations, memory_search_summaries. The Memory window edits pinned facts.
            """
        ),
        Topic(
            id: "security",
            title: "Security and privacy",
            summary: "Approvals, privacy filter, and secrets.",
            body: """
            Shell commands go through mac-shell and require approval unless they are the safe read-only set. The Orchestrator config apply tool also requires approval.

            Privacy filter (on-device PII redaction) is configured in Preferences → Security. Never put API keys in chat, YAML documents, or tool arguments — use the Preferences key fields / Keychain.

            Filesystem operations: Agents are restricted to Allowed Directories (configured in Preferences → Allowed Directories). Any attempt to read or write files outside these directories is blocked.

            The built-in Orchestrator is in-app only: it is not a separate HTTP agent id.
            """
        ),
        Topic(
            id: "allowed_directories",
            title: "Allowed Directories",
            summary: "Filesystem boundaries for reading and writing files.",
            body: """
            Agents, subagents, and tools (including read_file, write_file, edit_file, list_directory, and fast-filesystem) can only access files and folders inside the configured Allowed Directories.

            Manage approved directories in Preferences → Allowed Directories. You can choose folders using the native macOS folder picker, type custom paths, or reset to standard defaults (Documents, Downloads, Desktop, User Data).
            """
        ),
        Topic(
            id: "swarm",
            title: "Swarm",
            summary: "Leader plus specialist workspaces.",
            body: """
            Swarm Setup (Preferences) creates a leader workspace and specialists. @mention a specialist in chat, or enable auto-delegate. Sub-agent depth and child limits are per workspace.

            The Orchestrator spawn pool is independent of swarm_role but typically includes those specialists after the one-time seed.
            """
        ),
    ]

    public static func listTopics() -> [[String: String]] {
        topics.map { ["id": $0.id, "title": $0.title, "summary": $0.summary] }
    }

    public static func topic(idOrTitle: String) -> Topic? {
        let needle = idOrTitle.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return nil }
        return topics.first { $0.id == needle || $0.title.lowercased() == needle }
            ?? topics.first { $0.id.contains(needle) || $0.title.lowercased().contains(needle) }
    }
}
