import Foundation
import GrizzyClawCore

/// Handlers for Osaurus `ToolRegistry` tools surfaced as `grizzyclaw.*`.
public enum OsaurusParityToolHandlers {
    public static func handle(
        tool: String,
        arguments: [String: Any],
        workspaceId: String?
    ) -> String? {
        switch tool {
        case "todo": return todo(arguments: arguments, workspaceId: workspaceId)
        case "complete": return complete(arguments: arguments, workspaceId: workspaceId)
        case "clarify": return clarify(arguments: arguments)
        case "share_artifact": return shareArtifact(arguments: arguments)
        case "render_chart": return renderChart(arguments: arguments)
        case "methods_save": return methodsSave(arguments: arguments)
        case "methods_report": return methodsReport(arguments: arguments)
        case "memory_search_working": return memorySearchWorking(arguments: arguments)
        case "memory_search_conversations": return memorySearchConversations(arguments: arguments)
        case "memory_search_summaries": return memorySearchSummaries(arguments: arguments)
        case "memory_search_graph": return memorySearchGraph(arguments: arguments)
        case "spawn_subagent": return spawnSubagent(arguments: arguments, workspaceId: workspaceId)
        case "inspect": return inspect(arguments: arguments)
        case "help": return help(arguments: arguments)
        case "config": return config(arguments: arguments)
        case "read_file", "file_read", "fast_read_file":
            return readFile(arguments: arguments)
        case "write_file", "file_write", "fast_write_file":
            return writeFile(arguments: arguments)
        case "edit_file", "file_edit", "fast_edit_block":
            return editFile(arguments: arguments)
        case "list_directory", "dir_list", "fast_list_directory":
            return listDirectory(arguments: arguments)
        case "list_allowed_directories", "fast_list_allowed_directories":
            return listAllowedDirectories(arguments: arguments)
        case "create_directory", "fast_create_directory":
            return createDirectory(arguments: arguments)
        case "delete_file", "fast_delete_file":
            return deleteFile(arguments: arguments)
        default: return nil
        }
    }

    // MARK: - Tier 1

    private static func todo(arguments: [String: Any], workspaceId: String?) -> String {
        let md = stringArg("markdown", in: arguments)
        guard !md.isEmpty else {
            return ToolEnvelope.failure(
                tool: "grizzyclaw.todo",
                kind: "invalid_args",
                message: "Missing required argument `markdown`.",
                field: "markdown"
            )
        }
        do {
            try GrizzyClawPaths.ensureOsaurusParityDirectoryExists()
            let url = todosURL(workspaceId: workspaceId)
            let payload: [String: Any] = ["markdown": md, "updated_at": ISO8601DateFormatter().string(from: Date())]
            let data = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
            try data.write(to: url, options: .atomic)
            return ToolEnvelope.success(
                tool: "grizzyclaw.todo",
                result: [
                    "saved": true,
                    "storage_path": url.path,
                    "preview": String(md.replacingOccurrences(of: "\n", with: " ").prefix(200)),
                ]
            )
        } catch {
            return ToolEnvelope.fromError(error, tool: "grizzyclaw.todo")
        }
    }

    private static func complete(arguments: [String: Any], workspaceId: String?) -> String {
        let summary = stringArg("summary", in: arguments)
        guard !summary.isEmpty else {
            return ToolEnvelope.failure(
                tool: "grizzyclaw.complete",
                kind: "invalid_args",
                message: "Missing required argument `summary`.",
                field: "summary"
            )
        }
        if let rejection = OsaurusCompleteSummaryValidator.validationMessage(for: summary) {
            return ToolEnvelope.failure(
                tool: "grizzyclaw.complete",
                kind: "invalid_args",
                message: rejection,
                field: "summary",
                expected: "≥30 chars of meaningful prose; not a placeholder",
                retryable: false
            )
        }
        do {
            try GrizzyClawPaths.ensureOsaurusParityDirectoryExists()
            let todos = todosURL(workspaceId: workspaceId)
            if FileManager.default.fileExists(atPath: todos.path) {
                try? FileManager.default.removeItem(at: todos)
            }
            let doneURL = GrizzyClawPaths.osaurusParityDirectory.appendingPathComponent(
                "last_complete_\(workspaceStorageKey(workspaceId)).json",
                isDirectory: false
            )
            let payload: [String: Any] = ["summary": summary, "completed_at": ISO8601DateFormatter().string(from: Date())]
            let data = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
            try data.write(to: doneURL, options: .atomic)
            return ToolEnvelope.success(
                tool: "grizzyclaw.complete",
                result: [
                    "cleared_todos": true,
                    "summary": summary,
                    "storage_path": doneURL.path,
                ]
            )
        } catch {
            return ToolEnvelope.fromError(error, tool: "grizzyclaw.complete")
        }
    }

    private static func clarify(arguments: [String: Any]) -> String {
        let q = stringArg("question", in: arguments)
        guard !q.isEmpty else {
            return ToolEnvelope.failure(
                tool: "grizzyclaw.clarify",
                kind: "invalid_args",
                message: "Missing required argument `question`.",
                field: "question"
            )
        }
        if let raw = arguments["options"], !(raw is NSNull) {
            guard let arr = OsaurusArgumentCoercion.stringArray(raw) else {
                return ToolEnvelope.failure(
                    tool: "grizzyclaw.clarify",
                    kind: "invalid_args",
                    message:
                        "`options` must be an array of strings, got \(String(describing: type(of: raw))). "
                        + "Pass e.g. [\"Yes\", \"No\"].",
                    field: "options",
                    expected: "array of short string choices",
                    retryable: false
                )
            }
            let cleaned = OsaurusClarifyOptionsRules.normalizeOptions(arr)
            if cleaned.count > OsaurusClarifyOptionsRules.maxOptions {
                return ToolEnvelope.failure(
                    tool: "grizzyclaw.clarify",
                    kind: "invalid_args",
                    message:
                        "`options` is capped at \(OsaurusClarifyOptionsRules.maxOptions) entries (got \(cleaned.count)). "
                        + "Drop low-value choices or break the question into a follow-up.",
                    field: "options",
                    expected: "≤\(OsaurusClarifyOptionsRules.maxOptions) short string choices",
                    retryable: false
                )
            }
            for opt in cleaned where opt.count > OsaurusClarifyOptionsRules.maxOptionLength {
                return ToolEnvelope.failure(
                    tool: "grizzyclaw.clarify",
                    kind: "invalid_args",
                    message:
                        "Option `\(String(opt.prefix(40)))…` is \(opt.count) chars (>\(OsaurusClarifyOptionsRules.maxOptionLength)). "
                        + "Use short labels — put longer detail in `question`.",
                    field: "options",
                    expected: "each option ≤\(OsaurusClarifyOptionsRules.maxOptionLength) chars",
                    retryable: false
                )
            }
        }
        let options: [String] = {
            guard let raw = arguments["options"], !(raw is NSNull),
                let arr = OsaurusArgumentCoercion.stringArray(raw)
            else { return [] }
            return Array(OsaurusClarifyOptionsRules.normalizeOptions(arr).prefix(OsaurusClarifyOptionsRules.maxOptions))
        }()
        let allowMultiple = options.isEmpty ? false : (OsaurusArgumentCoercion.bool(arguments["allowMultiple"]) ?? false)
        var lines = ["Clarification needed:", q]
        if !options.isEmpty {
            lines.append("Options: " + options.joined(separator: " | "))
            if allowMultiple {
                lines.append("(User may select multiple.)")
            }
        }
        return ToolEnvelope.success(
            tool: "grizzyclaw.clarify",
            text: lines.joined(separator: "\n")
        )
    }

    // MARK: - Tier 4–5 stubs

    private static func shareArtifact(arguments: [String: Any]) -> String {
        let path = stringArg("path", in: arguments)
        let content = stringArg("content", in: arguments)
        let filename = stringArg("filename", in: arguments)
        let description = stringArg("description", in: arguments)
        if path.isEmpty && content.isEmpty && filename.isEmpty {
            return ToolEnvelope.failure(
                tool: "grizzyclaw.share_artifact",
                kind: "invalid_args",
                message: "Provide at least one of `path`, `content`, or `filename`.",
                field: "path"
            )
        }
        let expandedPath = (path as NSString).expandingTildeInPath
        var writtenPath = ""
        var warnings: [String] = []
        do {
            try GrizzyClawPaths.ensureArtifactsDirectoryExists()
            if !content.isEmpty {
                let destName: String
                if !filename.isEmpty {
                    destName = sanitizedArtifactFileName(filename)
                } else if !path.isEmpty {
                    destName = sanitizedArtifactFileName(URL(fileURLWithPath: expandedPath).lastPathComponent)
                } else {
                    destName = "artifact-\(UUID().uuidString.prefix(8)).txt"
                }
                let dest = GrizzyClawPaths.artifactsDirectory.appendingPathComponent(destName)
                try content.write(to: dest, atomically: true, encoding: .utf8)
                writtenPath = dest.path
            } else if !path.isEmpty, FileManager.default.fileExists(atPath: expandedPath) {
                let destName = sanitizedArtifactFileName(
                    filename.isEmpty ? URL(fileURLWithPath: expandedPath).lastPathComponent : filename
                )
                let dest = GrizzyClawPaths.artifactsDirectory.appendingPathComponent(destName)
                if dest.path != expandedPath {
                    if FileManager.default.fileExists(atPath: dest.path) {
                        try FileManager.default.removeItem(at: dest)
                    }
                    try FileManager.default.copyItem(atPath: expandedPath, toPath: dest.path)
                }
                writtenPath = dest.path
            } else if !path.isEmpty {
                warnings.append("Source path does not exist: \(path)")
            }
        } catch {
            return ToolEnvelope.failure(
                tool: "grizzyclaw.share_artifact",
                kind: "io_error",
                message: error.localizedDescription
            )
        }
        var result: [String: Any] = [
            "filename": filename,
            "description": description,
            "content": String(content.prefix(8_000)),
        ]
        if !writtenPath.isEmpty {
            result["path"] = writtenPath
        }
        return ToolEnvelope.success(
            tool: "grizzyclaw.share_artifact",
            result: result,
            warnings: warnings.isEmpty ? nil : warnings
        )
    }

    private static func sanitizedArtifactFileName(_ name: String) -> String {
        let base = URL(fileURLWithPath: name).lastPathComponent
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        let trimmed = base.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "artifact.txt" : trimmed
    }

    private static func renderChart(arguments: [String: Any]) -> String {
        OsaurusRenderChartParity.execute(tool: "grizzyclaw.render_chart", arguments: arguments)
    }

    private static func spawnSubagent(arguments: [String: Any], workspaceId: String?) -> String {
        let prompt = stringArg("prompt", in: arguments)
        guard !prompt.isEmpty else {
            return ToolEnvelope.failure(
                tool: "grizzyclaw.spawn_subagent",
                kind: "invalid_args",
                message: "Missing required argument `prompt`.",
                field: "prompt"
            )
        }
        let requested = stringArg("target_workspace", in: arguments)
        let resolved = OrchestratorSpawnPolicy.resolveTargetWorkspaceId(
            requested: requested.isEmpty ? nil : requested,
            currentWorkspaceId: workspaceId
        )
        guard let ws = resolved, !ws.isEmpty else {
            return ToolEnvelope.failure(
                tool: "grizzyclaw.spawn_subagent",
                kind: "invalid_args",
                message: "No workspace context for sub-agent spawn. Pass `target_workspace` or chat from a workspace.",
                retryable: false
            )
        }
        switch OrchestratorSpawnPolicy.admit(workspaceId: ws, activeSpawnCount: 0) {
        case .failure(let rejection):
            return ToolEnvelope.failure(
                tool: "grizzyclaw.spawn_subagent",
                kind: "spawn_rejected",
                message: rejection.message,
                retryable: false
            )
        case .success:
            break
        }
        let title = stringArg("title", in: arguments)
        let mode = stringArg("mode", in: arguments)
        let runId = GrizzyClawSubagentRegistry.shared.scheduleSpawn(
            workspaceId: ws,
            prompt: prompt,
            title: title.isEmpty ? nil : title,
            mode: mode.isEmpty ? nil : mode
        )
        return ToolEnvelope.success(
            tool: "grizzyclaw.spawn_subagent",
            result: [
                "run_id": runId,
                "status": "started",
                "target_workspace": ws,
                "note": "Sub-agent is running in the background. Check Multi-Agent or Sub-agents.",
            ]
        )
    }

    public static func spawnSubagentAsync(
        prompt: String,
        workspaceId: String?,
        title: String?,
        mode: String?,
        depth: Int,
        parentRunId: String? = nil,
        targetWorkspace: String? = nil,
        wait: Bool = false
    ) async -> String {
        let resolved = OrchestratorSpawnPolicy.resolveTargetWorkspaceId(
            requested: targetWorkspace,
            currentWorkspaceId: workspaceId
        )
        let ws = (resolved ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let orch = OrchestratorConfigurationStore.load()
        let nested = parentRunId != nil
        if !nested {
            let active = await GrizzyClawSubagentRegistry.shared.activeCount()
            switch OrchestratorSpawnPolicy.admit(
                workspaceId: ws,
                activeSpawnCount: active,
                configuration: orch
            ) {
            case .failure(let rejection):
                return ToolEnvelope.failure(
                    tool: "grizzyclaw.spawn_subagent",
                    kind: "spawn_rejected",
                    message: rejection.message,
                    retryable: false
                )
            case .success:
                break
            }
        }
        let outcome = await GrizzyClawSubagentRegistry.shared.trySpawn(
            workspaceId: ws,
            prompt: prompt,
            title: title.flatMap { $0.isEmpty ? nil : $0 },
            mode: mode.flatMap { $0.isEmpty ? nil : $0 },
            depth: max(1, depth),
            parentRunId: parentRunId,
            requireSubagentsEnabled: nested,
            timeoutSecondsOverride: nested ? nil : orch.budgets.normalized.maxElapsedSeconds
        )
        switch outcome {
        case .success(let runId):
            if wait {
                let timeout = TimeInterval(max(5, orch.budgets.normalized.maxElapsedSeconds))
                let finished = await GrizzyClawSubagentRegistry.shared.waitForRuns(
                    ids: [runId],
                    timeoutSeconds: timeout
                )
                let run = finished.first
                return ToolEnvelope.success(
                    tool: "grizzyclaw.spawn_subagent",
                    result: [
                        "run_id": runId,
                        "status": run?.status.rawValue ?? "unknown",
                        "target_workspace": ws,
                        "reply": run?.replyText ?? "",
                    ]
                )
            }
            return ToolEnvelope.success(
                tool: "grizzyclaw.spawn_subagent",
                result: [
                    "run_id": runId,
                    "status": "started",
                    "target_workspace": ws,
                    "note": "Sub-agent is running in the background. Check Multi-Agent or Sub-agents. Pass wait=true to join the result.",
                ]
            )
        case .failure(let err):
            return ToolEnvelope.failure(
                tool: "grizzyclaw.spawn_subagent",
                kind: "spawn_rejected",
                message: err.message,
                retryable: false
            )
        }
    }

    private static func inspect(arguments: [String: Any]) -> String {
        let payload = OrchestratorInspectService.handle(arguments: arguments)
        if (payload["ok"] as? Bool) == false {
            return ToolEnvelope.failure(
                tool: "grizzyclaw.inspect",
                kind: "inspect_error",
                message: (payload["message"] as? String) ?? "Inspect failed.",
                expected: payload["expected"] as? String,
                retryable: true
            )
        }
        return ToolEnvelope.success(tool: "grizzyclaw.inspect", result: payload)
    }

    private static func help(arguments: [String: Any]) -> String {
        let action = stringArg("action", in: arguments).lowercased()
        if action == "topics" || action.isEmpty {
            return ToolEnvelope.success(
                tool: "grizzyclaw.help",
                result: [
                    "action": "topics",
                    "topics": OrchestratorHelpCatalog.listTopics(),
                    "hint": "Call {action: 'read', topic: '<id>'} next. Answer GrizzyClaw questions from that text.",
                ]
            )
        }
        if action == "read" {
            let topicId = stringArg("topic", in: arguments)
            guard let topic = OrchestratorHelpCatalog.topic(idOrTitle: topicId) else {
                return ToolEnvelope.failure(
                    tool: "grizzyclaw.help",
                    kind: "not_found",
                    message: "Unknown topic `\(topicId)`. Call {action: 'topics'} for the list.",
                    field: "topic",
                    retryable: true
                )
            }
            return ToolEnvelope.success(
                tool: "grizzyclaw.help",
                result: [
                    "action": "read",
                    "id": topic.id,
                    "title": topic.title,
                    "body": topic.body,
                ]
            )
        }
        return ToolEnvelope.failure(
            tool: "grizzyclaw.help",
            kind: "invalid_args",
            message: "Unknown action `\(action)`. Use topics or read.",
            expected: "topics | read"
        )
    }

    private static func config(arguments: [String: Any]) -> String {
        let payload = OrchestratorConfigPatch.handle(arguments: arguments, apply: false)
        if (payload["ok"] as? Bool) == false {
            return ToolEnvelope.failure(
                tool: "grizzyclaw.config",
                kind: "config_error",
                message: (payload["message"] as? String) ?? "Config tool failed.",
                expected: payload["expected"] as? String,
                retryable: true
            )
        }
        return ToolEnvelope.success(tool: "grizzyclaw.config", result: payload)
    }

    // MARK: - Tier 2 methods

    private static func methodsSave(arguments: [String: Any]) -> String {
        let name = stringArg("name", in: arguments)
        let description = stringArg("description", in: arguments)
        let body = stringArg("body", in: arguments)
        let trigger = stringArg("trigger_text", in: arguments)
        guard !name.isEmpty && !description.isEmpty && !body.isEmpty else {
            return ToolEnvelope.failure(
                tool: "grizzyclaw.methods_save",
                kind: "invalid_args",
                message: "Requires non-empty `name`, `description`, and `body`.",
                field: "name"
            )
        }
        do {
            try GrizzyClawPaths.ensureOsaurusParityDirectoryExists()
            let url = GrizzyClawPaths.osaurusParityDirectory.appendingPathComponent("methods.json", isDirectory: false)
            var methods = loadMethodsArray(from: url)
            let id = UUID().uuidString.lowercased()
            methods.append([
                "id": id,
                "name": name,
                "description": description,
                "trigger_text": trigger,
                "body": body,
                "outcomes": ["loaded": 0, "succeeded": 0, "failed": 0],
            ])
            let root: [String: Any] = ["methods": methods]
            let data = try JSONSerialization.data(withJSONObject: root, options: [.sortedKeys])
            try data.write(to: url, options: .atomic)
            return ToolEnvelope.success(
                tool: "grizzyclaw.methods_save",
                result: ["method_id": id, "storage_path": url.path]
            )
        } catch {
            return ToolEnvelope.fromError(error, tool: "grizzyclaw.methods_save")
        }
    }

    private static func methodsReport(arguments: [String: Any]) -> String {
        let methodId = stringArg("method_id", in: arguments)
        let outcome = stringArg("outcome", in: arguments).lowercased()
        guard !methodId.isEmpty else {
            return ToolEnvelope.failure(
                tool: "grizzyclaw.methods_report",
                kind: "invalid_args",
                message: "Missing `method_id`.",
                field: "method_id"
            )
        }
        guard ["loaded", "succeeded", "failed"].contains(outcome) else {
            return ToolEnvelope.failure(
                tool: "grizzyclaw.methods_report",
                kind: "invalid_args",
                message: "`outcome` must be loaded, succeeded, or failed.",
                field: "outcome"
            )
        }
        do {
            try GrizzyClawPaths.ensureOsaurusParityDirectoryExists()
            let url = GrizzyClawPaths.osaurusParityDirectory.appendingPathComponent("methods.json", isDirectory: false)
            var methods = loadMethodsArray(from: url)
            guard let idx = methods.firstIndex(where: { ($0["id"] as? String)?.lowercased() == methodId.lowercased() }) else {
                return ToolEnvelope.failure(
                    tool: "grizzyclaw.methods_report",
                    kind: "not_found",
                    message: "No method with id `\(methodId)`.",
                    field: "method_id"
                )
            }
            var row = methods[idx]
            var oc = (row["outcomes"] as? [String: Any]) ?? [:]
            let prev = (oc[outcome] as? Int) ?? 0
            oc[outcome] = prev + 1
            if let notes = arguments["notes"] as? String, !notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                row["last_notes"] = notes
            }
            row["outcomes"] = oc
            methods[idx] = row
            let root: [String: Any] = ["methods": methods]
            let data = try JSONSerialization.data(withJSONObject: root, options: [.sortedKeys])
            try data.write(to: url, options: .atomic)
            return ToolEnvelope.success(
                tool: "grizzyclaw.methods_report",
                result: ["method_id": methodId, "outcome": outcome, "outcomes": oc]
            )
        } catch {
            return ToolEnvelope.fromError(error, tool: "grizzyclaw.methods_report")
        }
    }

    private static func loadMethodsArray(from url: URL) -> [[String: Any]] {
        guard let data = try? Data(contentsOf: url),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let arr = obj["methods"] as? [[String: Any]]
        else {
            return []
        }
        return arr
    }

    // MARK: - Tier 3 memory

    private static func memorySearchWorking(arguments: [String: Any]) -> String {
        let query = stringArg("query", in: arguments)
        guard !query.isEmpty else {
            return ToolEnvelope.failure(
                tool: "grizzyclaw.memory_search_working",
                kind: "invalid_args",
                message: "Missing `query`.",
                field: "query"
            )
        }
        let topK = max(1, min(50, intArg("top_k", in: arguments) ?? 10))
        let url = GrizzyClawPaths.osaurusParityDirectory.appendingPathComponent("working_memory.json", isDirectory: false)
        guard let data = try? Data(contentsOf: url),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = obj["items"] as? [[String: Any]]
        else {
            return ToolEnvelope.success(
                tool: "grizzyclaw.memory_search_working",
                result: [
                    "query": query,
                    "top_k": topK,
                    "matches": [],
                    "note": "No working_memory.json yet. Create ~/.grizzyclaw/osaurus_parity/working_memory.json with {\"items\":[{\"content\":\"...\"}]} to populate.",
                ]
            )
        }
        let needle = query.lowercased()
        var matches: [[String: Any]] = []
        for item in items {
            guard matches.count < topK else { break }
            let c = (item["content"] as? String) ?? ""
            if c.lowercased().contains(needle) {
                matches.append([
                    "preview": String(c.replacingOccurrences(of: "\n", with: " ").prefix(240)),
                ])
            }
        }
        return ToolEnvelope.success(
            tool: "grizzyclaw.memory_search_working",
            result: ["query": query, "top_k": topK, "matches": matches]
        )
    }

    private static func memorySearchConversations(arguments: [String: Any]) -> String {
        transcriptSearch(arguments: arguments, toolName: "memory_search_conversations", roleFilter: nil)
    }

    private static func memorySearchSummaries(arguments: [String: Any]) -> String {
        transcriptSearch(arguments: arguments, toolName: "memory_search_summaries", roleFilter: "assistant")
    }

    private static func transcriptSearch(arguments: [String: Any], toolName: String, roleFilter: String?) -> String {
        let query = stringArg("query", in: arguments)
        guard !query.isEmpty else {
            return ToolEnvelope.failure(
                tool: "grizzyclaw.\(toolName)",
                kind: "invalid_args",
                message: "Missing required argument `query`.",
                field: "query"
            )
        }
        let topK = max(1, min(50, intArg("top_k", in: arguments) ?? 10))
        do {
            try GrizzyClawPaths.ensureSessionsDirectoryExists()
            let root = GrizzyClawPaths.sessionsDirectory
            let fm = FileManager.default
            let urls =
                (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]))
                ?? []
            let lowerNeedle = query.lowercased()
            var matches: [[String: Any]] = []
            for u in urls where u.pathExtension.lowercased() == "json" {
                guard matches.count < topK else { break }
                guard let data = try? Data(contentsOf: u) else { continue }
                guard let obj = try? JSONSerialization.jsonObject(with: data) else { continue }
                guard let arr = obj as? [[String: Any]] else { continue }
                for (idx, row) in arr.enumerated() {
                    guard matches.count < topK else { break }
                    let role = (row["role"] as? String) ?? "user"
                    if let roleFilter {
                        guard role.lowercased() == roleFilter.lowercased() else { continue }
                    }
                    let content = (row["content"] as? String) ?? ""
                    if content.lowercased().contains(lowerNeedle) {
                        let preview = content
                            .replacingOccurrences(of: "\n", with: " ")
                            .trimmingCharacters(in: .whitespacesAndNewlines)
                        matches.append([
                            "file": u.lastPathComponent,
                            "role": role,
                            "turn_index": idx,
                            "preview": String(preview.prefix(240)),
                        ])
                    }
                }
            }
            return ToolEnvelope.success(
                tool: "grizzyclaw.\(toolName)",
                result: [
                    "query": query,
                    "top_k": topK,
                    "matches": matches,
                    "sessions_dir": root.path,
                ]
            )
        } catch {
            return ToolEnvelope.fromError(error, tool: "grizzyclaw.\(toolName)")
        }
    }

    private static func memorySearchGraph(arguments: [String: Any]) -> String {
        let query = stringArg("query", in: arguments)
        guard !query.isEmpty else {
            return ToolEnvelope.failure(
                tool: "grizzyclaw.memory_search_graph",
                kind: "invalid_args",
                message: "Missing `query`.",
                field: "query"
            )
        }
        return ToolEnvelope.success(
            tool: "grizzyclaw.memory_search_graph",
            result: [
                "query": query,
                "nodes": [],
                "edges": [],
                "note": "Graph memory is not implemented; stub returns an empty graph.",
            ]
        )
    }

    // MARK: - Paths

    private static func workspaceStorageKey(_ workspaceId: String?) -> String {
        let s = (workspaceId ?? "default").trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return "default" }
        return s.replacingOccurrences(of: "/", with: "_")
    }

    private static func todosURL(workspaceId: String?) -> URL {
        GrizzyClawPaths.osaurusParityDirectory.appendingPathComponent(
            "todos_\(workspaceStorageKey(workspaceId)).json",
            isDirectory: false
        )
    }

    // MARK: - Filesystem Tools (Constrained to Allowed Directories)

    private static func readFile(arguments: [String: Any]) -> String {
        let path = stringArg("path", in: arguments).isEmpty
            ? stringArg("filepath", in: arguments)
            : stringArg("path", in: arguments)
        guard !path.isEmpty else {
            return ToolEnvelope.failure(
                tool: "grizzyclaw.read_file",
                kind: "invalid_args",
                message: "Missing required argument `path`.",
                field: "path"
            )
        }
        let offset = intArg("offset", in: arguments)
        let limit = intArg("limit", in: arguments)
        let res = AllowedDirectoriesFileSystemService.readFile(path: path, offset: offset, limit: limit)
        if (res["ok"] as? Bool) == true {
            return ToolEnvelope.success(tool: "grizzyclaw.read_file", result: res)
        } else {
            return ToolEnvelope.failure(
                tool: "grizzyclaw.read_file",
                kind: "fs_error",
                message: (res["error"] as? String) ?? "Read failed"
            )
        }
    }

    private static func writeFile(arguments: [String: Any]) -> String {
        let path = stringArg("path", in: arguments).isEmpty
            ? stringArg("filepath", in: arguments)
            : stringArg("path", in: arguments)
        guard !path.isEmpty else {
            return ToolEnvelope.failure(
                tool: "grizzyclaw.write_file",
                kind: "invalid_args",
                message: "Missing required argument `path`.",
                field: "path"
            )
        }
        guard let content = arguments["content"] as? String else {
            return ToolEnvelope.failure(
                tool: "grizzyclaw.write_file",
                kind: "invalid_args",
                message: "Missing required argument `content`.",
                field: "content"
            )
        }
        let res = AllowedDirectoriesFileSystemService.writeFile(path: path, content: content)
        if (res["ok"] as? Bool) == true {
            return ToolEnvelope.success(tool: "grizzyclaw.write_file", result: res)
        } else {
            return ToolEnvelope.failure(
                tool: "grizzyclaw.write_file",
                kind: "fs_error",
                message: (res["error"] as? String) ?? "Write failed"
            )
        }
    }

    private static func editFile(arguments: [String: Any]) -> String {
        let path = stringArg("path", in: arguments).isEmpty
            ? stringArg("filepath", in: arguments)
            : stringArg("path", in: arguments)
        guard !path.isEmpty else {
            return ToolEnvelope.failure(
                tool: "grizzyclaw.edit_file",
                kind: "invalid_args",
                message: "Missing required argument `path`.",
                field: "path"
            )
        }
        let oldString = stringArg("old_string", in: arguments)
        guard !oldString.isEmpty else {
            return ToolEnvelope.failure(
                tool: "grizzyclaw.edit_file",
                kind: "invalid_args",
                message: "Missing required argument `old_string`.",
                field: "old_string"
            )
        }
        let newString = (arguments["new_string"] as? String) ?? ""
        let replaceAll = (arguments["replace_all"] as? Bool) ?? false

        let res = AllowedDirectoriesFileSystemService.editFile(
            path: path,
            oldString: oldString,
            newString: newString,
            replaceAll: replaceAll
        )
        if (res["ok"] as? Bool) == true {
            return ToolEnvelope.success(tool: "grizzyclaw.edit_file", result: res)
        } else {
            return ToolEnvelope.failure(
                tool: "grizzyclaw.edit_file",
                kind: "fs_error",
                message: (res["error"] as? String) ?? "Edit failed"
            )
        }
    }

    private static func listDirectory(arguments: [String: Any]) -> String {
        let pathRaw = stringArg("path", in: arguments)
        let path: String? = pathRaw.isEmpty ? nil : pathRaw
        let recursive = (arguments["recursive"] as? Bool) ?? false
        let limit = intArg("limit", in: arguments) ?? 100

        let res = AllowedDirectoriesFileSystemService.listDirectory(path: path, recursive: recursive, limit: limit)
        if (res["ok"] as? Bool) == true {
            return ToolEnvelope.success(tool: "grizzyclaw.list_directory", result: res)
        } else {
            return ToolEnvelope.failure(
                tool: "grizzyclaw.list_directory",
                kind: "fs_error",
                message: (res["error"] as? String) ?? "List failed"
            )
        }
    }

    private static func listAllowedDirectories(arguments: [String: Any]) -> String {
        let res = AllowedDirectoriesFileSystemService.listAllowedDirectories()
        return ToolEnvelope.success(tool: "grizzyclaw.list_allowed_directories", result: res)
    }

    private static func createDirectory(arguments: [String: Any]) -> String {
        let path = stringArg("path", in: arguments)
        guard !path.isEmpty else {
            return ToolEnvelope.failure(
                tool: "grizzyclaw.create_directory",
                kind: "invalid_args",
                message: "Missing required argument `path`.",
                field: "path"
            )
        }
        let res = AllowedDirectoriesFileSystemService.createDirectory(path: path)
        if (res["ok"] as? Bool) == true {
            return ToolEnvelope.success(tool: "grizzyclaw.create_directory", result: res)
        } else {
            return ToolEnvelope.failure(
                tool: "grizzyclaw.create_directory",
                kind: "fs_error",
                message: (res["error"] as? String) ?? "Create directory failed"
            )
        }
    }

    private static func deleteFile(arguments: [String: Any]) -> String {
        let path = stringArg("path", in: arguments)
        guard !path.isEmpty else {
            return ToolEnvelope.failure(
                tool: "grizzyclaw.delete_file",
                kind: "invalid_args",
                message: "Missing required argument `path`.",
                field: "path"
            )
        }
        let res = AllowedDirectoriesFileSystemService.deleteFile(path: path)
        if (res["ok"] as? Bool) == true {
            return ToolEnvelope.success(tool: "grizzyclaw.delete_file", result: res)
        } else {
            return ToolEnvelope.failure(
                tool: "grizzyclaw.delete_file",
                kind: "fs_error",
                message: (res["error"] as? String) ?? "Delete failed"
            )
        }
    }

    // MARK: - Arg helpers

    private static func stringArg(_ key: String, in arguments: [String: Any]) -> String {
        ((arguments[key] as? String) ?? String(describing: arguments[key] ?? ""))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func intArg(_ key: String, in arguments: [String: Any]) -> Int? {
        if let i = arguments[key] as? Int { return i }
        if let d = arguments[key] as? Double { return Int(d) }
        if let s = arguments[key] as? String { return Int(s.trimmingCharacters(in: .whitespacesAndNewlines)) }
        return nil
    }
}
