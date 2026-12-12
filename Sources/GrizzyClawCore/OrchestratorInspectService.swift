import Foundation

/// Live inspect surface for the built-in Orchestrator (`grizzyclaw_inspect`).
///
/// Broader than Osaurus: workspaces, MCP, scheduled tasks, skills, providers,
/// daemon socket, and Orchestrator identity — never secrets.
public enum OrchestratorInspectService {
    public enum Action: String, Sendable {
        case status
        case list
        case describe
    }

    public enum Scope: String, Sendable, CaseIterable {
        case workspaces
        case providers
        case mcp
        case scheduledTasks = "scheduled_tasks"
        case skills
        case models
        case orchestrator
    }

    public static func handle(arguments: [String: Any]) -> [String: Any] {
        let actionRaw = string(arguments["action"])?.lowercased() ?? "status"
        guard let action = Action(rawValue: actionRaw) else {
            return errorPayload(
                message: "Unknown action `\(actionRaw)`. Use status, list, or describe.",
                expected: "status | list | describe"
            )
        }
        switch action {
        case .status:
            return statusPayload()
        case .list:
            let scopeRaw = string(arguments["scope"])?.lowercased() ?? ""
            guard let scope = Scope(rawValue: scopeRaw) else {
                return errorPayload(
                    message: "List requires `scope`.",
                    expected: Scope.allCases.map(\.rawValue).joined(separator: ", ")
                )
            }
            return listPayload(scope: scope, filter: string(arguments["filter"]))
        case .describe:
            let scopeRaw = string(arguments["scope"])?.lowercased() ?? "workspaces"
            let item = string(arguments["id"]) ?? string(arguments["name"]) ?? string(arguments["item"]) ?? ""
            guard let scope = Scope(rawValue: scopeRaw) else {
                return errorPayload(
                    message: "Describe requires a valid `scope`.",
                    expected: Scope.allCases.map(\.rawValue).joined(separator: ", ")
                )
            }
            guard !item.isEmpty else {
                return errorPayload(message: "Describe requires `id` (or `name`).", expected: "non-empty id")
            }
            return describePayload(scope: scope, id: item)
        }
    }

    // MARK: - Status

    public static func statusPayload() -> [String: Any] {
        let orch = OrchestratorConfigurationStore.load()
        let user = (try? UserConfigLoader.loadUserConfigIfPresent()) ?? .empty
        let routing = (try? UserConfigLoader.loadRoutingExtras()) ?? .default
        let index = try? WorkspaceIndexLoader.load(from: GrizzyClawPaths.workspacesJSON)
        let workspaces = index?.workspaces ?? []
        let mcpURL = MCPServersFileIO.resolveJSONURL(mcpServersFile: user.mcpServersFile)
        let mcpRows = (try? MCPServersFileIO.load(url: mcpURL)) ?? []
        let tasks = (try? ScheduledTasksRepository.load()) ?? []
        let skills = (try? InstalledSkillStore.listInstalledSkills()) ?? []
        let daemonSocket = FileManager.default.fileExists(atPath: GrizzyClawPaths.daemonSocket.path)

        var suggestions: [String] = []
        if workspaces.isEmpty {
            suggestions.append("No workspaces yet — create one in Workspaces, or ask me to plan a specialist.")
        }
        if orch.spawnPoolIsEmpty, orch.didSeedExistingWorkspaces {
            suggestions.append("Spawn pool is empty — add workspaces under Preferences → Orchestrator → Delegation.")
        }
        if !user.hasOpenaiApiKey, !user.hasAnthropicApiKey, user.defaultLlmProvider == "openai" {
            suggestions.append("Default provider is OpenAI but no API key is set — add it in Preferences → LLM Providers.")
        }
        if mcpRows.isEmpty {
            suggestions.append("No MCP servers configured — add tools in Preferences → MCP Servers.")
        }

        return [
            "ok": true,
            "action": "status",
            "orchestrator": [
                "name": orch.effectiveDisplayName,
                "tools_disabled": orch.disableTools,
                "spawn_workspace_count": orch.spawnableWorkspaceIDs.count,
                "spawn_model_count": orch.spawnableModelNames.count,
                "spawn_permission": orch.spawnPermission.rawValue,
                "image_delegation": orch.imageDelegationEnabled,
                "applescript_delegation": orch.appleScriptDelegationEnabled,
                "local_handoff": orch.localHandoffEnabled,
                "ram_safety_preflight": orch.ramSafetyPreflightEnabled,
                "coexistence": orch.coexistenceEnabled,
            ],
            "app": [
                "name": user.appName,
                "theme": user.theme,
                "debug": user.debug,
                "default_provider": user.defaultLlmProvider,
                "default_model": user.defaultModel,
                "max_tokens": user.maxTokens,
                "session_persistence": user.sessionPersistence,
                "data_folder": GrizzyClawPaths.userDataDirectoryDisplay,
                "allowed_directories": user.resolvedAllowedDirectories,
                "has_openai_key": user.hasOpenaiApiKey,
                "has_anthropic_key": user.hasAnthropicApiKey,
                "has_openrouter_key": user.hasOpenrouterApiKey,
            ],
            "counts": [
                "workspaces": workspaces.count,
                "mcp_servers": mcpRows.count,
                "mcp_enabled": mcpRows.filter(\.enabled).count,
                "scheduled_tasks": tasks.count,
                "installed_skills": skills.count,
            ],
            "daemon": [
                "gateway_socket_present": daemonSocket,
                "auto_start": user.autoStartNativeDaemonAtLaunch,
            ],
            "active_workspace_id": index?.activeWorkspaceId ?? "",
            "system_prompt_preview": String((routing.systemPrompt).prefix(160)),
            "suggestions": suggestions,
            "next": "Use list with scope workspaces|providers|mcp|scheduled_tasks|skills|models|orchestrator. Use help for how GrizzyClaw works.",
        ]
    }

    // MARK: - List

    public static func listPayload(scope: Scope, filter: String?) -> [String: Any] {
        let needle = (filter ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        func matches(_ fields: [String]) -> Bool {
            guard !needle.isEmpty else { return true }
            return fields.contains { $0.lowercased().contains(needle) }
        }

        switch scope {
        case .workspaces:
            let rows = ((try? WorkspaceIndexLoader.load(from: GrizzyClawPaths.workspacesJSON))?.workspaces ?? [])
                .filter { matches([$0.id, $0.name, $0.description ?? "", $0.config?.string(forKey: "swarm_role") ?? ""]) }
                .map { workspaceSummary($0) }
            return ["ok": true, "action": "list", "scope": scope.rawValue, "items": rows]

        case .providers:
            let user = (try? UserConfigLoader.loadUserConfigIfPresent()) ?? .empty
            let rows: [[String: Any]] = [
                providerRow("ollama", enabled: user.isLlmProviderEnabled("ollama"), configured: !user.ollamaUrl.isEmpty),
                providerRow("lmstudio", enabled: user.isLlmProviderEnabled("lmstudio"), configured: !user.lmstudioUrl.isEmpty),
                providerRow("mlx", enabled: user.isLlmProviderEnabled("mlx"), configured: !user.mlxModel.isEmpty),
                providerRow("openai", enabled: user.isLlmProviderEnabled("openai"), configured: user.hasOpenaiApiKey),
                providerRow("anthropic", enabled: user.isLlmProviderEnabled("anthropic"), configured: user.hasAnthropicApiKey),
                providerRow("openrouter", enabled: user.isLlmProviderEnabled("openrouter"), configured: user.hasOpenrouterApiKey),
                providerRow("custom", enabled: user.isLlmProviderEnabled("custom"), configured: !user.customProviderUrl.isEmpty),
            ].filter { row in
                let id = (row["id"] as? String) ?? ""
                return matches([id])
            }
            return ["ok": true, "action": "list", "scope": scope.rawValue, "items": rows]

        case .mcp:
            let user = (try? UserConfigLoader.loadUserConfigIfPresent()) ?? .empty
            let url = MCPServersFileIO.resolveJSONURL(mcpServersFile: user.mcpServersFile)
            let rows = ((try? MCPServersFileIO.load(url: url)) ?? [])
                .filter { matches([$0.name]) }
                .map { row -> [String: Any] in
                    [
                        "id": row.name,
                        "enabled": row.enabled,
                        "transport": row.usesHTTPOrHTTPSMCPURL ? "http" : "stdio",
                    ]
                }
            return ["ok": true, "action": "list", "scope": scope.rawValue, "items": rows]

        case .scheduledTasks:
            let rows = ((try? ScheduledTasksRepository.load()) ?? [])
                .filter { matches([$0.taskId, $0.name, $0.cron, $0.message]) }
                .map { task -> [String: Any] in
                    [
                        "id": task.taskId,
                        "name": task.name,
                        "cron": task.cron,
                        "workspace_id": task.workspaceId ?? "",
                    ]
                }
            return ["ok": true, "action": "list", "scope": scope.rawValue, "items": rows]

        case .skills:
            let rows = ((try? InstalledSkillStore.listInstalledSkills()) ?? [])
                .filter { matches([$0.id, $0.title, $0.description]) }
                .map { skill -> [String: Any] in
                    ["id": skill.id, "title": skill.title, "description": String(skill.description.prefix(160))]
                }
            return ["ok": true, "action": "list", "scope": scope.rawValue, "items": rows]

        case .models:
            let user = (try? UserConfigLoader.loadUserConfigIfPresent()) ?? .empty
            var rows: [[String: Any]] = []
            func add(_ provider: String, _ model: String) {
                let m = model.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !m.isEmpty, matches([provider, m]) else { return }
                rows.append(["provider": provider, "model": m])
            }
            add("default", user.defaultModel)
            add("ollama", user.ollamaModel)
            add("lmstudio", user.lmstudioModel)
            add("mlx", user.mlxModel)
            add("openai", user.openaiModel)
            add("anthropic", user.anthropicModel)
            add("omlx", user.omlxModel)
            add("vmlx", user.vmlxModel)
            add("custom", user.customProviderModel)
            return ["ok": true, "action": "list", "scope": scope.rawValue, "items": rows]

        case .orchestrator:
            let orch = OrchestratorConfigurationStore.load()
            return [
                "ok": true,
                "action": "list",
                "scope": scope.rawValue,
                "items": [
                    [
                        "id": "orchestrator",
                        "name": orch.effectiveDisplayName,
                        "spawnable_workspaces": orch.spawnableWorkspaceIDs,
                        "spawnable_models": orch.spawnableModelNames,
                    ],
                ],
            ]
        }
    }

    // MARK: - Describe

    public static func describePayload(scope: Scope, id: String) -> [String: Any] {
        let needle = id.trimmingCharacters(in: .whitespacesAndNewlines)
        switch scope {
        case .workspaces:
            let index = try? WorkspaceIndexLoader.load(from: GrizzyClawPaths.workspacesJSON)
            guard let ws = index?.workspaces.first(where: {
                $0.id.caseInsensitiveCompare(needle) == .orderedSame
                    || $0.name.caseInsensitiveCompare(needle) == .orderedSame
            }) else {
                return errorPayload(message: "No workspace matching `\(needle)`.")
            }
            var detail = workspaceSummary(ws)
            detail["is_active"] = ws.id == index?.activeWorkspaceId
            detail["is_default"] = ws.isDefault ?? false
            detail["system_prompt_preview"] = String((ws.config?.string(forKey: "system_prompt") ?? "").prefix(240))
            detail["llm_provider"] = ws.config?.string(forKey: "llm_provider") ?? ""
            detail["subagents_enabled"] = ws.config?.bool(forKey: "subagents_enabled") ?? false
            detail["subagents_max_depth"] = ws.config?.int(forKey: "subagents_max_depth") ?? 2
            detail["subagents_max_children"] = ws.config?.int(forKey: "subagents_max_children") ?? 5
            return ["ok": true, "action": "describe", "scope": scope.rawValue, "item": detail]

        case .mcp:
            let user = (try? UserConfigLoader.loadUserConfigIfPresent()) ?? .empty
            let url = MCPServersFileIO.resolveJSONURL(mcpServersFile: user.mcpServersFile)
            let rows = (try? MCPServersFileIO.load(url: url)) ?? []
            guard let row = rows.first(where: { $0.name.caseInsensitiveCompare(needle) == .orderedSame }) else {
                return errorPayload(message: "No MCP server named `\(needle)`.")
            }
            var dict = row.dictionary
            dict.removeValue(forKey: "env")
            dict.removeValue(forKey: "headers")
            dict.removeValue(forKey: "apiKey")
            dict.removeValue(forKey: "api_key")
            dict.removeValue(forKey: "token")
            return [
                "ok": true,
                "action": "describe",
                "scope": scope.rawValue,
                "item": [
                    "id": row.name,
                    "enabled": row.enabled,
                    "transport": row.usesHTTPOrHTTPSMCPURL ? "http" : "stdio",
                    "has_command": (row.dictionary["command"] as? String)?.isEmpty == false,
                    "has_url": row.usesHTTPOrHTTPSMCPURL,
                    "config_keys": Array(dict.keys).sorted(),
                ],
            ]

        case .scheduledTasks:
            let tasks = (try? ScheduledTasksRepository.load()) ?? []
            guard let task = tasks.first(where: {
                $0.taskId.caseInsensitiveCompare(needle) == .orderedSame
                    || $0.name.caseInsensitiveCompare(needle) == .orderedSame
            }) else {
                return errorPayload(message: "No scheduled task matching `\(needle)`.")
            }
            return [
                "ok": true,
                "action": "describe",
                "scope": scope.rawValue,
                "item": [
                    "id": task.taskId,
                    "name": task.name,
                    "cron": task.cron,
                    "message_preview": String(task.message.prefix(240)),
                    "workspace_id": task.workspaceId ?? "",
                    "has_mcp_post_action": task.mcpPostAction != nil,
                ],
            ]

        case .skills:
            let skills = (try? InstalledSkillStore.listInstalledSkills()) ?? []
            guard let skill = skills.first(where: {
                $0.id.caseInsensitiveCompare(needle) == .orderedSame
                    || $0.title.caseInsensitiveCompare(needle) == .orderedSame
            }) else {
                return errorPayload(message: "No installed skill matching `\(needle)`.")
            }
            return [
                "ok": true,
                "action": "describe",
                "scope": scope.rawValue,
                "item": [
                    "id": skill.id,
                    "title": skill.title,
                    "description": skill.description,
                ],
            ]

        case .orchestrator:
            let orch = OrchestratorConfigurationStore.load()
            return [
                "ok": true,
                "action": "describe",
                "scope": scope.rawValue,
                "item": [
                    "name": orch.effectiveDisplayName,
                    "has_custom_persona": !orch.systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                    "temperature": orch.temperature.map { $0 as Any } ?? NSNull(),
                    "max_tokens": orch.maxTokens.map { $0 as Any } ?? NSNull(),
                    "spawn_permission": orch.spawnPermission.rawValue,
                    "spawnable_workspaces": orch.spawnableWorkspaceIDs,
                    "spawnable_models": orch.spawnableModelNames,
                    "budgets": [
                        "max_child_tokens": orch.budgets.maxChildTokens,
                        "max_child_turns": orch.budgets.maxChildTurns,
                        "max_child_tool_calls": orch.budgets.maxChildToolCalls,
                        "max_elapsed_seconds": orch.budgets.maxElapsedSeconds,
                        "max_parallel_spawns": orch.budgets.maxParallelSpawns,
                    ],
                    "local_handoff": orch.localHandoffEnabled,
                    "ram_safety_preflight": orch.ramSafetyPreflightEnabled,
                    "coexistence": orch.coexistenceEnabled,
                ],
            ]

        case .providers, .models:
            let listed = listPayload(scope: scope, filter: needle)
            return listed
        }
    }

    // MARK: - Helpers

    private static func workspaceSummary(_ ws: WorkspaceRecord) -> [String: Any] {
        [
            "id": ws.id,
            "name": ws.name,
            "description": ws.description ?? "",
            "icon": ws.icon ?? "",
            "swarm_role": ws.config?.string(forKey: "swarm_role") ?? "",
            "subagents_enabled": ws.config?.bool(forKey: "subagents_enabled") ?? false,
        ]
    }

    private static func providerRow(_ id: String, enabled: Bool, configured: Bool) -> [String: Any] {
        ["id": id, "enabled": enabled, "configured": configured]
    }

    private static func errorPayload(message: String, expected: String? = nil) -> [String: Any] {
        var obj: [String: Any] = ["ok": false, "message": message]
        if let expected { obj["expected"] = expected }
        return obj
    }

    private static func string(_ value: Any?) -> String? {
        guard let value else { return nil }
        if let s = value as? String {
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty ? nil : t
        }
        return nil
    }
}
