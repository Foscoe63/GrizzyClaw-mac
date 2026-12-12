import Foundation
import GrizzyClawAgent
import GrizzyClawCore
import GrizzyClawMLX

/// Shared LLM + tool loop for chat, gateway, scheduled, and watcher runs.
@MainActor
public enum AgentTurnExecutor {
    public static func runTurn(
        sessionId: String,
        userId: String,
        userMessage: String,
        userSnap: UserConfigSnapshot,
        routing: RoutingExtras,
        secrets: UserConfigSecrets,
        workspace: WorkspaceRecord,
        guiLlmOverride: GuiChatPreferences.LLM? = nil,
        options: AgentTurnOptions = AgentTurnOptions(),
        onAssistantToken: ((String) -> Void)? = nil
    ) async throws -> String {
        let outboundMessage = try PrivacyFilter.applyForSend(
            userMessage,
            settings: Self.privacySettings(from: userSnap),
            logContext: "run_turn_user_message"
        )

        var turns: [PersistedChatTurn] = []
        if options.reusePersistedSession {
            turns = try SessionPersistence.loadTurns(workspaceId: sessionId, userId: userId)
        }
        turns.append(PersistedChatTurn(role: "user", content: outboundMessage))

        let maxMsgs = workspace.config?.int(forKey: "max_session_messages") ?? userSnap.maxSessionMessages
        var messages = turns.map { ChatMessage(persistedTurn: $0) }

        var effectiveOptions = options
        effectiveOptions.execSafeCommandsSkipApproval = userSnap.execSafeCommandsSkipApproval

        try await runToolLoop(
            messages: &messages,
            sessionId: sessionId,
            userId: userId,
            maxMessages: maxMsgs,
            userSnap: userSnap,
            routing: routing,
            secrets: secrets,
            workspace: workspace,
            guiLlmOverride: guiLlmOverride,
            options: effectiveOptions,
            onAssistantToken: onAssistantToken,
            onAssistantMessageUpdated: nil,
            onMessagesUpdate: nil
        )

        if userSnap.sessionPersistence {
            let outTurns = messages.map { $0.toPersistedTurn() }
            try SessionPersistence.saveTurns(outTurns, workspaceId: sessionId, userId: userId)
            SessionPersistence.recordSessionFileModificationDate(workspaceId: sessionId, userId: userId)
        }

        return messages.last(where: { $0.role == .assistant })?
            .content
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    /// Runs the tool loop on an in-memory transcript (Chat tab). Caller owns persistence.
    public static func runTurnOnMessages(
        messages: inout [ChatMessage],
        sessionId: String,
        userId: String = SessionPersistence.defaultUserId,
        userSnap: UserConfigSnapshot,
        routing: RoutingExtras,
        secrets: UserConfigSecrets,
        workspace: WorkspaceRecord,
        guiLlmOverride: GuiChatPreferences.LLM? = nil,
        options: AgentTurnOptions = AgentTurnOptions(),
        onAssistantToken: ((String) -> Void)? = nil,
        onAssistantMessageUpdated: (() -> Void)? = nil,
        onMessagesUpdate: (([ChatMessage]) -> Void)? = nil
    ) async throws {
        if let idx = messages.lastIndex(where: { $0.role == .user }) {
            let outbound = try PrivacyFilter.applyForSend(
                messages[idx].content,
                settings: Self.privacySettings(from: userSnap),
                logContext: "chat_user_message"
            )
            if outbound != messages[idx].content {
                messages[idx].content = outbound
                onMessagesUpdate?(messages)
            }
        }

        let maxMsgs = workspace.config?.int(forKey: "max_session_messages") ?? userSnap.maxSessionMessages
        var effectiveOptions = options
        effectiveOptions.execSafeCommandsSkipApproval = userSnap.execSafeCommandsSkipApproval
        try await runToolLoop(
            messages: &messages,
            sessionId: sessionId,
            userId: userId,
            maxMessages: maxMsgs,
            userSnap: userSnap,
            routing: routing,
            secrets: secrets,
            workspace: workspace,
            guiLlmOverride: guiLlmOverride,
            options: effectiveOptions,
            onAssistantToken: onAssistantToken,
            onAssistantMessageUpdated: onAssistantMessageUpdated,
            onMessagesUpdate: onMessagesUpdate
        )
    }

    private static func runToolLoop(
        messages: inout [ChatMessage],
        sessionId: String,
        userId: String,
        maxMessages: Int,
        userSnap: UserConfigSnapshot,
        routing: RoutingExtras,
        secrets: UserConfigSecrets,
        workspace: WorkspaceRecord,
        guiLlmOverride: GuiChatPreferences.LLM?,
        options: AgentTurnOptions,
        onAssistantToken: ((String) -> Void)?,
        onAssistantMessageUpdated: (() -> Void)?,
        onMessagesUpdate: (([ChatMessage]) -> Void)?
    ) async throws {
        var disc = options.toolGating?.lastDiscovery?.mergingPythonInternalTools()
        if disc == nil {
            if let d = try? await MCPToolsDiscovery.discover(mcpServersFile: userSnap.mcpServersFile) {
                disc = d.mergingPythonInternalTools()
                options.toolGating?.applyDiscovery(d)
            }
        }

        let allowPairs = workspace.config?.mcpToolAllowlistPairs(forKey: "mcp_tool_allowlist") ?? []
        let filtered = (disc ?? MCPToolsDiscoveryResult(servers: [:], errorMessage: nil))
            .mergingPythonInternalTools()
            .filteredByWorkspaceAllowlist(allowPairs)
            .filteredByBuiltinToolFlags(workspaceConfig: workspace.config)

        let lastUserMessage = messages.last(where: { $0.role == .user })?
            .content
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        let providerHint = (
            guiLlmOverride?.provider
                ?? workspace.config?.string(forKey: "llm_provider")
                ?? userSnap.defaultLlmProvider
        ).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let nativePromptLikely = options.useNativeFunctionCalling
            && providerHint != "ollama"

        // Local MLX re-prefills the whole prompt each turn: list only relevant tools in the prompt too.
        let promptDiscovery = providerHint == "mlx"
            ? LocalModelToolSelector.select(from: filtered, userMessage: lastUserMessage)
            : filtered
        let mcpSuffix = MCPSystemPromptAugmentor.mcpSuffix(
            discovery: promptDiscovery,
            toolEnabled: { srv, tool in
                options.toolGating?.isToolOn(server: srv, tool: tool) ?? true
            },
            nativeToolsEnabled: nativePromptLikely
        )
        let skillSuffix = SkillPromptAugmentor.skillsSuffix(
            enabledSkillIDs: ClawHubSkillResolver.resolvedSkillIDs(user: userSnap, workspace: workspace)
        )
        let canvasSuffix = CanvasPromptAugmentor.suffix()
        let memLimit = workspace.config?.int(forKey: "memory_retrieval_limit") ?? userSnap.memoryRetrievalLimit
        let memorySuffix = await MemoryPromptAugmentor.suffix(
            userId: userId,
            workspace: workspace,
            query: lastUserMessage,
            maxFacts: max(1, memLimit),
            embedding: EmbeddingClient.resolve(user: userSnap, workspace: workspace, secrets: secrets)
        )
        let orch = OrchestratorConfigurationStore.load()
        let orchSuffix = orch.disableTools ? "" : OrchestratorSystemPromptBuilder.render(configuration: orch)
        let suffixParts = [orchSuffix, mcpSuffix, skillSuffix, canvasSuffix, memorySuffix, options.extraSystemPromptSuffix ?? ""]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let systemPromptSuffix: String? = suffixParts.isEmpty ? nil : suffixParts.joined(separator: "\n\n")

        let resolved = try ChatParameterResolver.resolve(
            user: userSnap,
            routing: routing,
            secrets: secrets,
            workspace: workspace,
            guiLlmOverride: guiLlmOverride,
            systemPromptSuffix: systemPromptSuffix
        )

        var didDirectSchedulerRun = false
        var didDirectSchedulerDelete = false
        if SchedulerChatDirectActions.shouldHandleDelete(userMessage: lastUserMessage),
           let direct = await SchedulerChatDirectActions.executeIfNeeded(
               userMessage: lastUserMessage,
               sessionId: sessionId,
               config: userSnap
           )
        {
            didDirectSchedulerDelete = true
            messages.append(ChatMessage(role: .assistant, content: "Deleting scheduled task(s) now."))
            onAssistantMessageUpdated?()
            onMessagesUpdate?(messages)
            messages.append(ChatMessage(role: .tool, content: direct))
            onAssistantMessageUpdated?()
            onMessagesUpdate?(messages)
        } else if SchedulerChatDirectActions.shouldHandleRun(userMessage: lastUserMessage),
           let direct = await SchedulerChatDirectActions.executeIfNeeded(
               userMessage: lastUserMessage,
               sessionId: sessionId,
               config: userSnap
           )
        {
            didDirectSchedulerRun = true
            messages.append(ChatMessage(role: .assistant, content: "Running scheduled task(s) now."))
            onAssistantMessageUpdated?()
            onMessagesUpdate?(messages)
            messages.append(ChatMessage(role: .tool, content: direct))
            onAssistantMessageUpdated?()
            onMessagesUpdate?(messages)
        }

        var toolRound = 0
        let usageInfoContainer = LLMStreamSessionBox.UsageInfoContainer()
        let lmStudioState = LLMStreamSessionBox.LMStudioSessionState()
        let nativeEnabled = options.useNativeFunctionCalling && ProviderNativeTools.supports(resolved)
        let providerTools: [[String: Any]]? = {
            guard nativeEnabled else { return nil }
            let enabled: (String, String) -> Bool = { srv, tool in
                options.toolGating?.isToolOn(server: srv, tool: tool) ?? true
            }
            switch resolved {
            case .mlx:
                // Local models re-prefill every tool schema each turn (~30 s for 200+ tools): send a relevant subset.
                let history = messages.filter { $0.role != .user }.map(\.content).joined(separator: "\n")
                var used = Set<String>()
                for tools in filtered.servers.values {
                    for t in tools where history.contains(t.name) { used.insert(t.name) }
                }
                let subset = LocalModelToolSelector.select(
                    from: filtered, userMessage: lastUserMessage, usedToolNames: used)
                return ProviderNativeTools.openAITools(from: subset, toolEnabled: enabled)
            case .openAICompatible, .lmStudioV1, .bedrockConverse:
                return ProviderNativeTools.openAITools(from: filtered, toolEnabled: enabled)
            case .anthropic:
                return ProviderNativeTools.anthropicTools(from: filtered, toolEnabled: enabled)
            }
        }()
        while toolRound < options.maxToolRounds {
            toolRound += 1
            let trimmed: [ChatMessage]
            if case .mlx = resolved {
                // Stable window start so the local model's KV cache survives between turns of a long chat.
                trimmed = SessionTrim.trimChunked(messages, maxMessages: maxMessages)
            } else {
                trimmed = SessionTrim.trim(messages, maxMessages: maxMessages)
            }
            messages.append(ChatMessage(role: .assistant, content: ""))
            onAssistantMessageUpdated?()
            onMessagesUpdate?(messages)
            guard let assistantIndex = messages.indices.last else { break }

            let nativeToolCallsContainer = LLMStreamSessionBox.NativeToolCallsContainer()
            let reasoningContainer = LLMStreamSessionBox.ReasoningContainer()
            let stream = stream(
                for: resolved,
                conversation: trimmed,
                usageInfoContainer: usageInfoContainer,
                tools: providerTools,
                nativeToolCallsContainer: nativeEnabled ? nativeToolCallsContainer : nil,
                reasoningContainer: reasoningContainer,
                lmStudioState: lmStudioState,
                onProviderStatus: options.onProviderStatus
            )
            var assistantText = ""
            for try await piece in stream {
                if Task.isCancelled { break }
                assistantText += piece
                messages[assistantIndex].content = assistantText
                if !reasoningContainer.text.isEmpty {
                    messages[assistantIndex].reasoningContent = reasoningContainer.text
                }
                onAssistantToken?(piece)
                onMessagesUpdate?(messages)
            }
            if !reasoningContainer.text.isEmpty {
                messages[assistantIndex].reasoningContent = reasoningContainer.text
            }

            if let usage = usageInfoContainer.info, !usage.isEmpty {
                let telemetry = Self.telemetry(from: usage)
                messages[assistantIndex].telemetry = telemetry
                UsageTelemetryStore.append(
                    UsageTelemetryEvent(
                        providerId: resolved.providerId,
                        model: resolved.modelId,
                        workspaceId: sessionId,
                        promptTokens: telemetry.promptTokens,
                        completionTokens: telemetry.completionTokens,
                        totalTokens: telemetry.totalTokens,
                        estimatedCostUSD: telemetry.estimatedCostUSD
                    )
                )
            }

            let nativeCalls = nativeToolCallsContainer.calls
            if !nativeCalls.isEmpty {
                messages[assistantIndex].nativeToolCalls = nativeCalls.map(NativeToolCallRecord.init(from:))
                onAssistantMessageUpdated?()
                onMessagesUpdate?(messages)

                let executed = await executeNativeToolCalls(
                    nativeCalls,
                    options: options,
                    sessionId: sessionId,
                    userId: userId,
                    userSnap: userSnap,
                    discovery: options.toolGating?.lastDiscovery?.mergingPythonInternalTools() ?? filtered,
                    messages: messages
                )
                if executed.isEmpty { break }
                for item in executed {
                    messages.append(
                        ChatMessage(role: .tool, content: item.content, toolCallId: item.toolCallId)
                    )
                    attachToolArtifacts(item.content, to: &messages, assistantIndex: assistantIndex)
                }
                onAssistantMessageUpdated?()
                onMessagesUpdate?(messages)
                continue
            }

            let assistantSnapshot = assistantText
            let jsonBodies = await Task.detached(priority: .userInitiated) { @Sendable in
                ToolCallCommandParsing.findToolCallJsonObjects(in: assistantSnapshot)
            }.value
            messages[assistantIndex].content = await Task.detached(priority: .userInitiated) { @Sendable in
                CanvasExtraction.stripMLXChannelFormat(
                    ToolCallCommandParsing.stripToolCallBlocks(assistantSnapshot)
                )
            }.value
            attachTextArtifacts(to: &messages, assistantIndex: assistantIndex)
            onAssistantMessageUpdated?()
            onMessagesUpdate?(messages)

            if jsonBodies.isEmpty {
                if workspace.config?.bool(forKey: "swarm_auto_delegate") == true,
                   let index = try? WorkspaceIndexLoader.load(from: GrizzyClawPaths.workspacesJSON)
                {
                    let delegated = await SwarmAutoDelegate.spawnFromAssistantReply(
                        assistantText: messages[assistantIndex].content,
                        leader: workspace,
                        workspaces: index.workspaces
                    )
                    if !delegated.isEmpty {
                        messages.append(
                            ChatMessage(
                                role: .tool,
                                content: "[Swarm] Delegated to specialists: \(delegated.map(\.displayLine).joined(separator: ", ")). Check Multi-Agent or Sub-agents."
                            )
                        )
                        onAssistantMessageUpdated?()
                        onMessagesUpdate?(messages)
                        if SwarmConsensus.isEnabled(for: workspace) {
                            await synthesizeSwarmConsensus(
                                delegations: delegated,
                                leader: workspace,
                                userQuery: lastUserMessage,
                                resolved: resolved,
                                messages: &messages,
                                usageInfoContainer: usageInfoContainer,
                                onAssistantToken: onAssistantToken,
                                onAssistantMessageUpdated: onAssistantMessageUpdated,
                                onMessagesUpdate: onMessagesUpdate,
                                onProviderStatus: options.onProviderStatus
                            )
                        }
                    }
                }
                if !didDirectSchedulerRun, !didDirectSchedulerDelete,
                   let direct = await SchedulerChatDirectActions.executeIfNeeded(
                       userMessage: lastUserMessage,
                       assistantText: assistantSnapshot,
                       sessionId: sessionId,
                       config: userSnap
                   )
                {
                    if SchedulerChatDirectActions.shouldHandleDelete(userMessage: lastUserMessage)
                        || SchedulerChatDirectActions.shouldInferDeleteFromAssistant(
                            assistantSnapshot,
                            userMessage: lastUserMessage
                        )
                    {
                        didDirectSchedulerDelete = true
                    } else {
                        didDirectSchedulerRun = true
                    }
                    messages.append(ChatMessage(role: .tool, content: direct))
                    onAssistantMessageUpdated?()
                    onMessagesUpdate?(messages)
                    continue
                }
                if ToolCallCommandParsing.looksLikeToolCallAttempt(in: assistantSnapshot) {
                    let hint =
                        "[Tool result grizzyclaw.tool_format]\n"
                        + "**Tool call was not executed.** GrizzyClaw only runs tools emitted as plain text:\n"
                        + "TOOL_CALL = { \"mcp\": \"server_name\", \"tool\": \"tool_name\", \"arguments\": { ... } }\n"
                        + "Do NOT use `<tool_call>` XML tags or empty tool-call placeholders. "
                        + "Put the full JSON object on one line with valid \"arguments\": { ... }. "
                        + "Retry immediately with a correct TOOL_CALL."
                    messages.append(ChatMessage(role: .tool, content: hint + McpToolTranscriptFormatting.llmFollowUpInstructionSuffix))
                    onAssistantMessageUpdated?()
                    onMessagesUpdate?(messages)
                    continue
                }
                break
            }

            var parts: [String] = []
            for body in jsonBodies {
                guard let obj = ToolCallCommandParsing.parseToolCallPayload(body) else { continue }
                let mcpName = ToolCallCommandParsing.normalizeMcpIdentifier(
                    ((obj["mcp"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                )
                var toolName = ToolCallCommandParsing.normalizeMcpIdentifier(
                    ((obj["tool"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                )
                if toolName.isEmpty, !mcpName.isEmpty {
                    let toolList = options.toolGating?.lastDiscovery?.mergingPythonInternalTools().servers[mcpName] ?? []
                    if toolList.count == 1 {
                        toolName = toolList[0].name
                    }
                }
                var args = obj["arguments"] as? [String: Any] ?? [:]
                if args.isEmpty, toolName.lowercased().contains("search"),
                   let q = heuristicSearchQuery(from: messages)
                {
                    args = ["query": q]
                }
                if mcpName.isEmpty || toolName.isEmpty { continue }

                if let result = await executeToolCall(
                    mcpName: mcpName,
                    toolName: toolName,
                    arguments: args,
                    options: options,
                    sessionId: sessionId,
                    userId: userId,
                    userSnap: userSnap,
                    discovery: options.toolGating?.lastDiscovery?.mergingPythonInternalTools()
                ) {
                    parts.append(result)
                }
            }

            if parts.isEmpty { break }
            var toolUserMsg = parts.joined(separator: "\n\n")
            toolUserMsg += McpToolTranscriptFormatting.llmFollowUpInstructionSuffix
            messages.append(ChatMessage(role: .tool, content: toolUserMsg))
            attachToolArtifacts(toolUserMsg, to: &messages, assistantIndex: assistantIndex)
            onAssistantMessageUpdated?()
            onMessagesUpdate?(messages)
        }

        ingestConversationMemory(
            messages: messages,
            userId: userId,
            sessionId: sessionId,
            workspace: workspace
        )
    }

    private static func ingestConversationMemory(
        messages: [ChatMessage],
        userId: String,
        sessionId: String,
        workspace: WorkspaceRecord
    ) {
        let utterance = messages.reversed().first(where: { message in
            guard message.role == .user else { return false }
            let text = message.content.trimmingCharacters(in: .whitespacesAndNewlines)
            return !text.hasPrefix("[Tool") && !text.hasPrefix("TOOL_CALL")
        })?.content
        guard let utterance else { return }
        ConversationMemoryCapture.ingestUserUtterance(
            utterance,
            userId: userId,
            workspace: workspace,
            sourceSessionId: sessionId
        )
    }

    private static func synthesizeSwarmConsensus(
        delegations: [SwarmDelegation],
        leader: WorkspaceRecord,
        userQuery: String,
        resolved: ResolvedLLMStreamRequest,
        messages: inout [ChatMessage],
        usageInfoContainer: LLMStreamSessionBox.UsageInfoContainer,
        onAssistantToken: ((String) -> Void)?,
        onAssistantMessageUpdated: (() -> Void)?,
        onMessagesUpdate: (([ChatMessage]) -> Void)?,
        onProviderStatus: (@Sendable (String) -> Void)?
    ) async {
        onProviderStatus?("Waiting for specialists…")
        let timeout = SwarmConsensus.waitTimeoutSeconds(for: leader)
        let runs = await GrizzyClawSubagentRegistry.shared.waitForRuns(
            ids: delegations.map(\.runId),
            timeoutSeconds: timeout
        )
        var replies: [(slug: String, reply: String)] = []
        for d in delegations {
            let run = runs.first(where: { $0.id == d.runId })
            let text = run?.replyText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !text.isEmpty {
                replies.append((d.slug, text))
            } else if let run {
                replies.append((d.slug, "(\(run.status.rawValue)) \(run.line)"))
            }
        }
        guard !replies.isEmpty else { return }
        GrizzyClawSwarmActivityStore.appendLine("CONSENSUS synthesizing \(replies.count) specialist replies")
        messages.append(
            ChatMessage(role: .tool, content: SwarmConsensus.transcriptNote(specialistReplies: replies))
        )
        onAssistantMessageUpdated?()
        onMessagesUpdate?(messages)

        messages.append(ChatMessage(role: .assistant, content: ""))
        onAssistantMessageUpdated?()
        onMessagesUpdate?(messages)
        guard let synthIndex = messages.indices.last else { return }
        let synthConversation = [
            ChatMessage(role: .user, content: userQuery),
            ChatMessage(role: .user, content: SwarmConsensus.synthesisPrompt(userQuery: userQuery, specialistReplies: replies)),
        ]
        let synthStream = stream(
            for: resolved,
            conversation: synthConversation,
            usageInfoContainer: usageInfoContainer,
            tools: nil,
            nativeToolCallsContainer: nil,
            reasoningContainer: nil,
            lmStudioState: nil,
            onProviderStatus: onProviderStatus
        )
        var synthText = ""
        do {
            for try await piece in synthStream {
                if Task.isCancelled { break }
                synthText += piece
                messages[synthIndex].content = synthText
                onAssistantToken?(piece)
                onMessagesUpdate?(messages)
            }
        } catch {
            if synthText.isEmpty {
                messages[synthIndex].content = replies.map { "**@\($0.slug)**\n\($0.reply)" }.joined(separator: "\n\n")
            }
        }
        attachTextArtifacts(to: &messages, assistantIndex: synthIndex)
        onAssistantMessageUpdated?()
        onMessagesUpdate?(messages)
    }

    private static func attachTextArtifacts(to messages: inout [ChatMessage], assistantIndex: Int) {
        guard messages.indices.contains(assistantIndex) else { return }
        let extracted = ChatArtifactExtractor.extract(from: messages[assistantIndex].content)
        guard !extracted.isEmpty else { return }
        var existing = messages[assistantIndex].artifacts
        let existingKeys = Set(existing.map { "\($0.kind.rawValue):\($0.content)" })
        for art in extracted where !existingKeys.contains("\(art.kind.rawValue):\(art.content)") {
            existing.append(art)
        }
        messages[assistantIndex].artifacts = existing
    }

    private static func attachToolArtifacts(
        _ transcript: String,
        to messages: inout [ChatMessage],
        assistantIndex: Int
    ) {
        guard messages.indices.contains(assistantIndex) else { return }
        let extra = ChatArtifactExtractor.fromToolTranscript(transcript)
        guard !extra.isEmpty else { return }
        messages[assistantIndex].artifacts.append(contentsOf: extra)
    }

    private static func heuristicSearchQuery(from messages: [ChatMessage]) -> String? {
        let users = messages.filter { $0.role == .user }
        let pick = users.reversed().first(where: { !$0.content.hasPrefix("[Tool output]") }) ?? users.last
        let t = pick?.content.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return t.isEmpty ? nil : t
    }

    private struct ExecutedNativeTool {
        let toolCallId: String
        let content: String
    }

    private static func executeNativeToolCalls(
        _ calls: [NativeToolCall],
        options: AgentTurnOptions,
        sessionId: String,
        userId: String,
        userSnap: UserConfigSnapshot,
        discovery: MCPToolsDiscoveryResult,
        messages: [ChatMessage]
    ) async -> [ExecutedNativeTool] {
        var out: [ExecutedNativeTool] = []
        for call in calls {
            let (server, tool) = call.splitServerTool()
            var args = call.parsedArguments()
            if args.isEmpty, tool.lowercased().contains("search"),
               let q = heuristicSearchQuery(from: messages)
            {
                args = ["query": q]
            }
            guard let body = await executeToolCall(
                mcpName: server,
                toolName: tool,
                arguments: args,
                options: options,
                sessionId: sessionId,
                userId: userId,
                userSnap: userSnap,
                discovery: discovery
            ) else { continue }
            out.append(ExecutedNativeTool(toolCallId: call.id, content: body + McpToolTranscriptFormatting.llmFollowUpInstructionSuffix))
        }
        return out
    }

    @MainActor
    private static func executeToolCall(
        mcpName: String,
        toolName: String,
        arguments: [String: Any],
        options: AgentTurnOptions,
        sessionId: String,
        userId: String,
        userSnap: UserConfigSnapshot,
        discovery: MCPToolsDiscoveryResult?
    ) async -> String? {
        let (canonMcp, canonTool) = options.toolGating?.resolvedMcpToolPair(modelMcp: mcpName, modelTool: toolName)
            ?? (mcpName, toolName)
        let merged = discovery ?? options.toolGating?.lastDiscovery?.mergingPythonInternalTools()

        if !ToolCallValidation.isKnownTool(server: canonMcp, tool: canonTool, discovery: merged) {
            return "[Tool result \(canonMcp).\(canonTool)]\n"
                + ToolCallValidation.invalidToolMessage(
                    requestedServer: canonMcp,
                    requestedTool: canonTool,
                    discovery: merged
                )
        }

        if let gating = options.toolGating, !gating.isToolOn(server: mcpName, tool: toolName) {
            return AgentToolGatingMessages.disabledToolResult(canonMcp: canonMcp, canonTool: canonTool)
        }

        if ToolApprovalPolicy.requiresApproval(
            server: canonMcp,
            tool: canonTool,
            arguments: arguments,
            skipSafeCommands: options.execSafeCommandsSkipApproval,
            alwaysAllowedPairs: options.approvalSessionState?.alwaysAllowedPairs ?? []
        ) {
            guard let handler = options.toolApprovalHandler else {
                return "[Tool result \(canonMcp).\(canonTool)]\n**⏸ Tool execution blocked.** Approve shell commands in chat when prompted."
            }
            let request = ToolApprovalRequest(
                server: canonMcp,
                tool: canonTool,
                arguments: arguments,
                summary: ToolApprovalPolicy.summary(server: canonMcp, tool: canonTool, arguments: arguments),
                risk: ToolApprovalPolicy.risk(server: canonMcp, tool: canonTool)
            )
            let decision = await handler(request)
            switch decision {
            case .deny(let reason):
                let why = reason?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "User denied this tool call."
                return "[Tool result \(canonMcp).\(canonTool)]\n**⏸ Tool execution denied.** \(why)"
            case .alwaysAllow:
                options.approvalSessionState?.alwaysAllowedPairs.insert(request.pairKey)
                fallthrough
            case .approve:
                break
            }
        }

        if canonMcp == "grizzyclaw" {
            var args = arguments
            if canonTool == "spawn_subagent",
               args["parent_run_id"] == nil,
               userId.hasPrefix("subagent_")
            {
                args["parent_run_id"] = String(userId.dropFirst("subagent_".count))
            }
            let r = await GrizzyClawInternalToolStubs.resultAsync(
                tool: canonTool,
                arguments: args,
                workspaceId: sessionId,
                config: userSnap
            )
            return "[Tool result \(canonMcp).\(canonTool)]\n\(r)"
        }

        let bundledServer: String
        let bundledTool: String
        if canonMcp == GrizzyClawAirFirstPartyToolCatalog.airServerName,
            let delegated = GrizzyClawAirFirstPartyToolCatalog.osaurusDelegation(server: canonMcp, tool: canonTool)
        {
            bundledServer = delegated.0
            bundledTool = delegated.1
        } else {
            bundledServer = canonMcp
            bundledTool = canonTool
        }

        if let bundled = await OsaurusBundledPluginToolHandlers.bundledResultIfApplicableFromMainActor(
            server: bundledServer,
            tool: bundledTool,
            arguments: arguments
        ) {
            return "[Tool result \(canonMcp).\(canonTool)]\n\(bundled)"
        }

        do {
            let r = try await MCPToolCaller.call(
                mcpServersFile: userSnap.mcpServersFile,
                mcpServer: canonMcp,
                tool: canonTool,
                arguments: arguments
            )
            return "[Tool result \(canonMcp).\(canonTool)]\n\(r)"
        } catch {
            return "[Tool error \(canonMcp).\(canonTool)]\n\(error.localizedDescription)"
        }
    }

    private static func stream(
        for resolved: ResolvedLLMStreamRequest,
        conversation: [ChatMessage],
        usageInfoContainer: LLMStreamSessionBox.UsageInfoContainer,
        tools: [[String: Any]]? = nil,
        nativeToolCallsContainer: LLMStreamSessionBox.NativeToolCallsContainer? = nil,
        reasoningContainer: LLMStreamSessionBox.ReasoningContainer? = nil,
        lmStudioState: LLMStreamSessionBox.LMStudioSessionState? = nil,
        onProviderStatus: (@Sendable (String) -> Void)? = nil
    ) -> AsyncThrowingStream<String, Error> {
        let toolsContainer = tools.map { LLMStreamSessionBox.ProviderToolsContainer(tools: $0) }
        switch resolved {
        case .openAICompatible(let p):
            return OpenAICompatibleStreamClient.stream(
                parameters: p,
                conversation: conversation,
                usageInfoContainer: usageInfoContainer,
                toolsContainer: toolsContainer,
                nativeToolCallsContainer: nativeToolCallsContainer,
                reasoningContainer: reasoningContainer
            )
        case .anthropic(let p):
            return AnthropicStreamClient.stream(
                parameters: p,
                conversation: conversation,
                usageInfoContainer: usageInfoContainer,
                toolsContainer: toolsContainer,
                nativeToolCallsContainer: nativeToolCallsContainer,
                reasoningContainer: reasoningContainer
            )
        case .lmStudioV1(let p):
            return LMStudioV1StreamClient.stream(
                parameters: p,
                conversation: conversation,
                usageInfoContainer: usageInfoContainer,
                reasoningContainer: reasoningContainer,
                toolsContainer: toolsContainer,
                nativeToolCallsContainer: nativeToolCallsContainer,
                sessionState: lmStudioState
            )
        case .mlx(let p):
            return MLXStreamClient.stream(
                parameters: p,
                conversation: conversation,
                tools: tools,
                nativeToolCallsContainer: nativeToolCallsContainer,
                onLoadStatus: { text in
                    onProviderStatus?(text)
                }
            )
        case .bedrockConverse(let p):
            return BedrockConverseStreamClient.stream(
                parameters: p,
                conversation: conversation,
                usageInfoContainer: usageInfoContainer,
                toolsContainer: toolsContainer,
                nativeToolCallsContainer: nativeToolCallsContainer
            )
        }
    }

    private static func telemetry(from usage: [String: Any]) -> MessageTelemetry {
        let prompt = Int((usage["prompt_tokens"] as? NSNumber)?.intValue ?? 0)
        let completion = Int((usage["completion_tokens"] as? NSNumber)?.intValue ?? 0)
        let total = Int((usage["total_tokens"] as? NSNumber)?.intValue ?? prompt + completion)
        // Estimate cost: rough $0.01/M input tokens, $0.03/M output tokens (varies by model)
        let costUSD: Double? = {
            guard let pricePerMillionInput = usage["input_cost_per_1m_tokens"] as? Double,
                  let pricePerMillionOutput = usage["output_cost_per_1m_tokens"] as? Double else {
                // Fallback: rough estimate based on total tokens
                guard total > 0 else { return nil }
                let inputRatio = Double(prompt) / Double(total)
                let outputRatio = 1.0 - inputRatio
                return (inputRatio * 0.01 + outputRatio * 0.03) * Double(total) / 1_000_000
            }
            return (Double(prompt) * pricePerMillionInput + Double(completion) * pricePerMillionOutput) / 1_000_000
        }()
        return MessageTelemetry(promptTokens: prompt, completionTokens: completion, totalTokens: total, estimatedCostUSD: costUSD)
    }

    private static func privacySettings(from snap: UserConfigSnapshot) -> PrivacyFilterSettings {
        PrivacyFilterSettings(
            enabled: snap.privacyFilterEnabled,
            redactBeforeCloudSend: snap.privacyFilterRedactBeforeCloudSend,
            failClosed: snap.privacyFilterFailClosed
        )
    }
}
