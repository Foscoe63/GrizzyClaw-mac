import Combine
import Foundation
import GrizzyClawAgent
import GrizzyClawCore
import GrizzyClawMLX

/// Result of `ChatSessionModel.runUsageBenchmark` (Swift `Result` requires `Failure: Error`).
public enum UsageBenchmarkOutcome: Sendable {
    case succeeded(elapsedMs: Double, approxTokens: Int)
    case failed(String)
}

/// Drives OpenAI-compatible streaming for the Chat tab (workspace + `config.yaml` merge).
@MainActor
public final class ChatSessionModel: ObservableObject {
    @Published public private(set) var messages: [ChatMessage] = []
    /// Bumps at most once per run-loop turn while streaming so views can use `onChange` without observing `[ChatMessage]` (avoids “updated multiple times per frame”).
    @Published public private(set) var assistantCanvasObservationEpoch: UInt64 = 0
    @Published public private(set) var statusLine: String?
    @Published public private(set) var infoLine: String?
    @Published public private(set) var isStreaming = false
    /// True after the last connection test failed (shows Retry in Chat).
    @Published public private(set) var connectionTestFailed = false

    private var streamTask: Task<Void, Never>?
    private var coalesceAssistantCanvasEpochTask: Task<Void, Never>?
    private let toolApprovalSessionState = ToolApprovalSessionState()
    @Published public private(set) var pendingToolApproval: ToolApprovalRequest?
    private var toolApprovalContinuation: CheckedContinuation<ToolApprovalDecision, Never>?

    public init() {}

    private func bumpAssistantCanvasObservationImmediate() {
        assistantCanvasObservationEpoch &+= 1
    }

    /// Coalesces many streaming token updates into one epoch bump per main run-loop turn.
    private func scheduleCoalescedAssistantCanvasObservation() {
        guard coalesceAssistantCanvasEpochTask == nil else { return }
        coalesceAssistantCanvasEpochTask = Task { @MainActor in
            defer { coalesceAssistantCanvasEpochTask = nil }
            await Task.yield()
            assistantCanvasObservationEpoch &+= 1
        }
    }

    /// Rough token estimate for the Conversation history dialog (Python `get_session_summary` parity: ~bytes/4).
    public var approximateSessionTokens: Int {
        messages.reduce(0) { $0 + $1.content.utf8.count } / 4
    }

    /// One line: `Current session: N messages, ~Xk tokens` (matches `conversation_history_dialog.py`).
    public var sessionSummaryLine: String {
        let n = messages.count
        let k = approximateSessionTokens / 1000
        return "Current session: \(n) messages, ~\(k)k tokens"
    }

    /// Composer actions (e.g. Run) can surface short feedback in the info banner.
    public func setChatBannerInfo(_ text: String?) {
        infoLine = text
    }

    public func resolvePendingToolApproval(_ decision: ToolApprovalDecision) {
        pendingToolApproval = nil
        toolApprovalContinuation?.resume(returning: decision)
        toolApprovalContinuation = nil
    }

    private func requestToolApproval(_ request: ToolApprovalRequest) async -> ToolApprovalDecision {
        await withCheckedContinuation { continuation in
            pendingToolApproval = request
            toolApprovalContinuation = continuation
        }
    }

    public func cancel() {
        streamTask?.cancel()
    }

    /// Re-runs the same connection test as **Test connection** (after a failure), with a short delay for flaky localhost stacks.
    public func retryConnectionTest(
        workspaceStore: WorkspaceStore,
        configStore: ConfigStore,
        selectedWorkspaceId: String?,
        guiLlmOverride: GuiChatPreferences.LLM? = nil
    ) {
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 400_000_000)
            await self?.runConnectionTest(
                workspaceStore: workspaceStore,
                configStore: configStore,
                selectedWorkspaceId: selectedWorkspaceId,
                guiLlmOverride: guiLlmOverride
            )
        }
    }

    /// Reload messages from `~/.grizzyclaw/sessions/{ws}_gui_user.json` when the workspace changes.
    public func syncWorkspace(selectedWorkspaceId: String?, config: UserConfigSnapshot) {
        streamTask?.cancel()
        statusLine = nil
        infoLine = nil
        guard config.sessionPersistence else {
            messages = []
            bumpAssistantCanvasObservationImmediate()
            return
        }
        guard let wid = selectedWorkspaceId else {
            messages = []
            bumpAssistantCanvasObservationImmediate()
            return
        }
        do {
            let external = SessionPersistence.hasSessionFileChangedSinceRecorded(workspaceId: wid)
            let turns = try SessionPersistence.loadTurns(workspaceId: wid)
            messages = Self.mapTurns(turns)
            bumpAssistantCanvasObservationImmediate()
            SessionPersistence.recordSessionFileModificationDate(workspaceId: wid)
            if !messages.isEmpty {
                infoLine = external
                    ? "Session file was updated on disk. Loaded \(messages.count) message(s)."
                    : "Restored \(messages.count) message(s) from disk for this workspace."
            } else if external {
                infoLine = "Session file changed on disk; it is currently empty."
            }
        } catch {
            statusLine = error.localizedDescription
            GrizzyClawLog.error("session sync failed: \(error.localizedDescription)")
            messages = []
            bumpAssistantCanvasObservationImmediate()
        }
    }

    public func clearChat(selectedWorkspaceId: String?, config: UserConfigSnapshot) {
        streamTask?.cancel()
        toolApprovalSessionState.reset()
        messages = []
        bumpAssistantCanvasObservationImmediate()
        statusLine = nil
        infoLine = nil
        guard config.sessionPersistence, let wid = selectedWorkspaceId else { return }
        try? SessionPersistence.clearFile(workspaceId: wid)
    }

    /// Starts a fresh thread: archives the current session file (if it had messages), then saves an empty session (A2).
    public func newChatArchivingPrevious(selectedWorkspaceId: String?, config: UserConfigSnapshot) {
        streamTask?.cancel()
        toolApprovalSessionState.reset()
        statusLine = nil
        infoLine = nil
        guard config.sessionPersistence else {
            messages = []
            bumpAssistantCanvasObservationImmediate()
            infoLine = "Turn on session_persistence in config to archive chats on disk."
            return
        }
        guard let wid = selectedWorkspaceId else {
            statusLine = "Select a workspace first."
            return
        }
        do {
            if let archived = try SessionPersistence.archiveCurrentSessionIfNonEmpty(workspaceId: wid) {
                infoLine = "Previous chat archived to \(archived.lastPathComponent). New chat started."
            } else {
                infoLine = "New chat started."
            }
            messages = []
            bumpAssistantCanvasObservationImmediate()
            try SessionPersistence.saveTurns([], workspaceId: wid)
            SessionPersistence.recordSessionFileModificationDate(workspaceId: wid)
        } catch {
            statusLine = error.localizedDescription
        }
    }

    /// Re-reads the session file from disk (same as switching workspace away and back).
    public func reloadSessionFromDisk(selectedWorkspaceId: String?, config: UserConfigSnapshot) {
        _ = reloadSessionFromDiskReturningCount(selectedWorkspaceId: selectedWorkspaceId, config: config)
    }

    /// Reloads from disk and returns how many messages are now in memory (for Conversation history alerts).
    @discardableResult
    public func reloadSessionFromDiskReturningCount(
        selectedWorkspaceId: String?,
        config: UserConfigSnapshot
    ) -> Int {
        syncWorkspace(selectedWorkspaceId: selectedWorkspaceId, config: config)
        return messages.count
    }

    /// Edits a user message and re-sends the conversation from that point.
    public func editMessage(id: UUID, newContent: String) {
        guard let idx = messages.firstIndex(where: { $0.id == id && $0.role == .user }) else { return }
        messages[idx].content = newContent
        // Remove all assistant/tool messages after this user message
        let count = messages.count
        for _ in (idx + 1)..<count {
            messages.remove(at: idx + 1)
        }
        bumpAssistantCanvasObservationImmediate()
    }

    /// Archives the full transcript and continues from ``messageId`` (inclusive) as a new thread.
    public func branchFrom(messageId: UUID, selectedWorkspaceId: String?, config: UserConfigSnapshot) {
        guard config.sessionPersistence else {
            statusLine = "Turn on session_persistence to branch conversations."
            return
        }
        guard let wid = selectedWorkspaceId else {
            statusLine = "Select a workspace first."
            return
        }
        guard let idx = messages.firstIndex(where: { $0.id == messageId }) else { return }
        streamTask?.cancel()
        let prefix = Array(messages.prefix(idx + 1))
        do {
            let archived = try SessionPersistence.branchFromPrefix(
                prefix.map { $0.toPersistedTurn() },
                workspaceId: wid
            )
            messages = prefix
            bumpAssistantCanvasObservationImmediate()
            statusLine = nil
            if let archived {
                infoLine = "Branched here. Previous chat archived to \(archived.lastPathComponent)."
            } else {
                infoLine = "Branched conversation from this message."
            }
        } catch {
            statusLine = error.localizedDescription
        }
    }

    /// Regenerates the assistant response starting from a given message index.
    public func regenerate(fromIndex idx: Int, workspaceStore: WorkspaceStore?, configStore: ConfigStore?, guiChatPrefs: GuiChatPrefsStore?, selectedWorkspaceId: String?) {
        guard idx < messages.count, messages[idx].role == .user else { return }
        // Remove all assistant/tool messages after this user message
        let count = messages.count
        for _ in (idx + 1)..<count {
            messages.remove(at: idx + 1)
        }
        bumpAssistantCanvasObservationImmediate()
        // Re-send from this user message
        let userMsg = messages[idx]
        send(
            text: userMsg.content,
            workspaceStore: workspaceStore,
            configStore: configStore,
            guiChatPrefs: guiChatPrefs,
            selectedWorkspaceId: selectedWorkspaceId,
            guiLlmOverride: nil,
            isRegeneration: true
        )
    }

    /// Imports JSON or Markdown (export format) into the current workspace and saves (A6).
    public func importConversationViaPanel(selectedWorkspaceId: String?, config: UserConfigSnapshot) {
        guard config.sessionPersistence else {
            statusLine = "Turn on session_persistence to import into the session file."
            return
        }
        guard let wid = selectedWorkspaceId else {
            statusLine = "Select a workspace first."
            return
        }
        ChatImportPresenter.presentOpenPanel { [weak self] url in
            guard let self, let url else { return }
            do {
                let data = try Data(contentsOf: url)
                let turns = try ChatImportParser.parse(data: data, filenameHint: url.lastPathComponent)
                self.streamTask?.cancel()
                self.messages = Self.mapTurns(turns)
                self.bumpAssistantCanvasObservationImmediate()
                try SessionPersistence.saveTurns(turns, workspaceId: wid)
                SessionPersistence.recordSessionFileModificationDate(workspaceId: wid)
                self.statusLine = nil
                self.infoLine = "Imported \(turns.count) message(s) from \(url.lastPathComponent)."
            } catch {
                self.statusLine = error.localizedDescription
                GrizzyClawLog.error("session import failed: \(error.localizedDescription)")
            }
        }
    }

    public func testConnection(
        workspaceStore: WorkspaceStore,
        configStore: ConfigStore,
        selectedWorkspaceId: String?,
        guiLlmOverride: GuiChatPreferences.LLM? = nil
    ) {
        Task { [weak self] in
            await self?.runConnectionTest(
                workspaceStore: workspaceStore,
                configStore: configStore,
                selectedWorkspaceId: selectedWorkspaceId,
                guiLlmOverride: guiLlmOverride
            )
        }
    }

    private func runConnectionTest(
        workspaceStore: WorkspaceStore,
        configStore: ConfigStore,
        selectedWorkspaceId: String?,
        guiLlmOverride: GuiChatPreferences.LLM? = nil
    ) async {
        connectionTestFailed = false
        statusLine = nil
        infoLine = nil
        let secrets: UserConfigSecrets
        do {
            secrets = try UserConfigLoader.loadSecretsWithKeychain()
        } catch {
            GrizzyClawLog.error("secrets load failed (connection test): \(error.localizedDescription)")
            secrets = .empty
        }
        let userSnap = configStore.snapshot
        let routing = configStore.routingExtras
        guard let idx = workspaceStore.index else {
            statusLine = "No workspaces file found. Create a workspace on the Workspaces tab."
            return
        }
        let wid = selectedWorkspaceId ?? idx.activeWorkspaceId
        guard let wid else {
            statusLine = "Select a workspace in the Workspaces tab."
            return
        }
        guard let ws = idx.workspaces.first(where: { $0.id == wid }) else {
            statusLine = "Workspace not found."
            return
        }
        let resolved: ResolvedLLMStreamRequest
        do {
            resolved = try ChatParameterResolver.resolve(
                user: userSnap,
                routing: routing,
                secrets: secrets,
                workspace: ws,
                guiLlmOverride: guiLlmOverride
            )
        } catch {
            statusLine = Self.formatError(error)
            return
        }
        let result = await ChatConnectionTest.ping(resolved: resolved)
        if result.ok {
            connectionTestFailed = false
            infoLine = result.message
            statusLine = nil
        } else {
            connectionTestFailed = true
            infoLine = nil
            statusLine = LLMErrorHints.formattedPingFailureMessage(result.message)
        }
    }

    public func send(
        text: String,
        workspaceStore: WorkspaceStore?,
        configStore: ConfigStore?,
        guiChatPrefs: GuiChatPrefsStore?,
        selectedWorkspaceId: String?,
        guiLlmOverride: GuiChatPreferences.LLM? = nil,
        isRegeneration: Bool = false,
        imagePaths: [String] = []
    ) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty || !imagePaths.isEmpty else { return }
        streamTask?.cancel()
        streamTask = Task { [weak self] in
            guard let self else { return }
            await self.performSend(
                text: trimmed,
                workspaceStore: workspaceStore,
                configStore: configStore,
                guiChatPrefs: guiChatPrefs,
                selectedWorkspaceId: selectedWorkspaceId,
                guiLlmOverride: guiLlmOverride,
                isRegeneration: isRegeneration,
                imagePaths: imagePaths
            )
        }
    }

    private func performSend(
        text: String,
        workspaceStore: WorkspaceStore?,
        configStore: ConfigStore?,
        guiChatPrefs: GuiChatPrefsStore?,
        selectedWorkspaceId: String?,
        guiLlmOverride: GuiChatPreferences.LLM? = nil,
        isRegeneration: Bool = false,
        imagePaths: [String] = []
    ) async {
        statusLine = nil
        infoLine = nil
        isStreaming = true
        if !isRegeneration {
            statusLine = "Discovering MCP tools…"
        }

        guard let cs = configStore else {
            statusLine = "Config store unavailable."
            return
        }
        guard let wsStore = workspaceStore else {
            statusLine = "Workspace store unavailable."
            return
        }

        defer {
            isStreaming = false
            let wid = selectedWorkspaceId ?? wsStore.index?.activeWorkspaceId
            persistSession(workspaceId: wid, config: cs.snapshot)
        }

        let secrets: UserConfigSecrets
        do {
            secrets = try UserConfigLoader.loadSecretsWithKeychain()
        } catch {
            GrizzyClawLog.error("secrets load failed (send): \(error.localizedDescription)")
            secrets = .empty
        }

        cs.reload()
        let userSnap = cs.snapshot
        let routing = cs.routingExtras

        guard let idx = wsStore.index else {
            statusLine = "No workspaces file found."
            return
        }
        let wid = selectedWorkspaceId ?? idx.activeWorkspaceId
        guard let wid else {
            statusLine = "Select a workspace in the Workspaces tab."
            return
        }
        guard let ws = idx.workspaces.first(where: { $0.id == wid }) else {
            statusLine = "Workspace not found."
            return
        }

        let outboundText: String
        do {
            outboundText = try PrivacyFilter.applyForSend(
                text,
                settings: PrivacyFilterSettings(
                    enabled: userSnap.privacyFilterEnabled,
                    redactBeforeCloudSend: userSnap.privacyFilterRedactBeforeCloudSend,
                    failClosed: userSnap.privacyFilterFailClosed
                ),
                logContext: "chat_composer"
            )
        } catch {
            statusLine = Self.formatError(error)
            GrizzyClawLog.error("chat privacy block: \(error.localizedDescription)")
            return
        }

        if !isRegeneration {
            var effectiveImagePaths = imagePaths
            if !imagePaths.isEmpty {
                let resolved = try? ChatParameterResolver.resolve(
                    user: userSnap,
                    routing: routing,
                    secrets: secrets,
                    workspace: ws,
                    guiLlmOverride: guiLlmOverride
                )
                if let resolved {
                    let (providerId, modelId) = Self.providerModel(from: resolved)
                    if !VisionModelSupport.supportsVision(providerId: providerId, modelId: modelId) {
                        effectiveImagePaths = []
                        infoLine = VisionModelSupport.unsupportedVisionMessage(
                            providerId: providerId,
                            modelId: modelId
                        )
                    }
                }
            }
            let attachments = effectiveImagePaths.map { ChatImageAttachment(filePath: $0) }
            let userText = outboundText.isEmpty ? "Describe this image." : outboundText
            messages.append(ChatMessage(role: .user, content: userText, imageAttachments: attachments))
        }

        // Evaluate dynamic routing rules (only when no explicit GUI override is active)
        let effectiveLlmOverride: GuiChatPreferences.LLM? = {
            if guiLlmOverride?.provider?.isEmpty == false || guiLlmOverride?.model?.isEmpty == false {
                return guiLlmOverride
            }
            let rules = ModelRoutingRulesStore.load()
            guard !rules.isEmpty else { return guiLlmOverride }
            let tokenEstimate = messages.reduce(0) { $0 + $1.content.utf8.count } / 4
            if let route = ModelRoutingEngine.evaluate(
                rules: rules,
                prompt: outboundText,
                workspaceId: wid,
                conversationTokenEstimate: tokenEstimate
            ) {
                infoLine = "Routed via \"\(route.ruleName)\" → \(route.provider)/\(route.model)"
                return GuiChatPreferences.LLM(provider: route.provider, model: route.model)
            }
            return guiLlmOverride
        }()

        var transcript = messages
        do {
            if let resolved = try? ChatParameterResolver.resolve(
                user: userSnap,
                routing: routing,
                secrets: secrets,
                workspace: ws,
                guiLlmOverride: effectiveLlmOverride
            ), case .mlx = resolved {
                statusLine = "Loading MLX model (first run may take several minutes)…"
            } else {
                statusLine = nil
            }
            try await AgentTurnExecutor.runTurnOnMessages(
                messages: &transcript,
                sessionId: wid,
                userSnap: userSnap,
                routing: routing,
                secrets: secrets,
                workspace: ws,
                guiLlmOverride: effectiveLlmOverride,
                options: AgentTurnOptions(
                    maxToolRounds: 12,
                    toolGating: guiChatPrefs,
                    approvalSessionState: toolApprovalSessionState,
                    toolApprovalHandler: { [weak self] request in
                        await self?.requestToolApproval(request) ?? .deny(reason: "Chat session ended.")
                    },
                    onProviderStatus: { @Sendable [weak self] text in
                        Task { @MainActor in
                            self?.statusLine = text
                        }
                    }
                ),
                onAssistantToken: { [weak self] _ in
                    self?.scheduleCoalescedAssistantCanvasObservation()
                },
                onAssistantMessageUpdated: { [weak self] in
                    self?.bumpAssistantCanvasObservationImmediate()
                },
                onMessagesUpdate: { [weak self] updated in
                    self?.messages = updated
                }
            )
            if Task.isCancelled {
                infoLine = "Cancelled."
                statusLine = nil
            } else {
                statusLine = nil
            }
        } catch is CancellationError {
            infoLine = "Cancelled."
            statusLine = nil
        } catch {
            if Task.isCancelled || Self.isCancellationLikeError(error) {
                infoLine = "Cancelled."
                statusLine = nil
                return
            }
            statusLine = Self.formatError(error)
            GrizzyClawLog.error("chat stream error: \(error.localizedDescription)")
        }
    }

    private static func isCancellationLikeError(_ error: Error) -> Bool {
        if let u = error as? URLError, u.code == .cancelled { return true }
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain, ns.code == NSURLErrorCancelled { return true }
        return false
    }

    private func persistSession(workspaceId: String?, config: UserConfigSnapshot) {
        guard config.sessionPersistence, let wid = workspaceId else { return }
        let turns = messages.map { $0.toPersistedTurn() }
        try? SessionPersistence.saveTurns(turns, workspaceId: wid)
        SessionPersistence.recordSessionFileModificationDate(workspaceId: wid)
    }

    private static func mapTurns(_ turns: [PersistedChatTurn]) -> [ChatMessage] {
        turns.map { ChatMessage(persistedTurn: $0) }
    }

    private static func stream(
        for resolved: ResolvedLLMStreamRequest,
        conversation: [ChatMessage],
        usageInfoContainer: LLMStreamSessionBox.UsageInfoContainer
    ) -> AsyncThrowingStream<String, Error> {
        switch resolved {
        case .openAICompatible(let p):
            return OpenAICompatibleStreamClient.stream(parameters: p, conversation: conversation, usageInfoContainer: usageInfoContainer)
        case .anthropic(let p):
            return AnthropicStreamClient.stream(parameters: p, conversation: conversation, usageInfoContainer: usageInfoContainer)
        case .lmStudioV1(let p):
            return LMStudioV1StreamClient.stream(parameters: p, conversation: conversation, usageInfoContainer: usageInfoContainer)
        case .bedrockConverse(let p):
            return BedrockConverseStreamClient.stream(
                parameters: p,
                conversation: conversation,
                usageInfoContainer: usageInfoContainer
            )
        case .mlx(let p):
            return MLXStreamClient.stream(parameters: p, conversation: conversation)
        }
    }

    private static func providerModel(from resolved: ResolvedLLMStreamRequest) -> (String, String) {
        switch resolved {
        case .openAICompatible(let p):
            return (p.providerId, p.model)
        case .anthropic(let p):
            return (p.providerId, p.model)
        case .lmStudioV1(let p):
            return (p.providerId, p.model)
        case .bedrockConverse(let p):
            return (p.providerId, p.modelId)
        case .mlx(let p):
            return ("mlx", p.modelId)
        }
    }

    private static func formatError(_ error: Error) -> String {
        LLMErrorHints.formattedMessage(for: error)
    }

    /// One completion for `UsageDashboardDialog` benchmark — does not modify `messages` (parity with Python `process_message` stream).
    public func runUsageBenchmark(
        workspaceStore: WorkspaceStore,
        configStore: ConfigStore,
        selectedWorkspaceId: String?,
        guiLlmOverride: GuiChatPreferences.LLM? = nil
    ) async -> UsageBenchmarkOutcome {
        let secrets: UserConfigSecrets
        do {
            secrets = try UserConfigLoader.loadSecretsWithKeychain()
        } catch {
            return .failed(error.localizedDescription)
        }
        guard let idx = workspaceStore.index else {
            return .failed("No workspaces file found.")
        }
        let wid = selectedWorkspaceId ?? idx.activeWorkspaceId
        guard let wid else {
            return .failed("No active workspace.")
        }
        guard let ws = idx.workspaces.first(where: { $0.id == wid }) else {
            return .failed("Workspace not found.")
        }
        let maxMsgs = ws.config?.int(forKey: "max_session_messages") ?? configStore.snapshot.maxSessionMessages
        let resolved: ResolvedLLMStreamRequest
        do {
            resolved = try ChatParameterResolver.resolve(
                user: configStore.snapshot,
                routing: configStore.routingExtras,
                secrets: secrets,
                workspace: ws,
                guiLlmOverride: guiLlmOverride,
                systemPromptSuffix: nil
            )
        } catch {
            return .failed(Self.formatError(error))
        }
        let convo: [ChatMessage] = [ChatMessage(role: .user, content: "Reply with exactly: OK")]
        let trimmed = SessionTrim.trim(convo, maxMessages: maxMsgs)
        let t0 = CFAbsoluteTimeGetCurrent()
        var out = ""
        let _usageContainer = LLMStreamSessionBox.UsageInfoContainer()
        do {
            for try await piece in Self.stream(for: resolved, conversation: trimmed, usageInfoContainer: _usageContainer) {
                out += piece
            }
        } catch {
            return .failed(Self.formatError(error))
        }
        let elapsedMs = (CFAbsoluteTimeGetCurrent() - t0) * 1000
        let approx = out.split { $0.isWhitespace || $0.isNewline }.filter { !$0.isEmpty }.count
        return .succeeded(elapsedMs: elapsedMs, approxTokens: max(approx, 0))
    }

    /// Writes the current transcript via a save panel (Markdown or JSON).
    public func exportConversationViaPanel() {
        guard !messages.isEmpty else {
            statusLine = "Nothing to export."
            return
        }
        ChatExportPresenter.presentSavePanel(messages: messages) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let message):
                self.infoLine = message
                self.statusLine = nil
            case .failure(let err):
                self.statusLine = err.localizedDescription
                GrizzyClawLog.error("export failed: \(err.localizedDescription)")
            }
        }
    }

    // MARK: - Multi-agent swarm

    @Published public private(set) var activeAgents: [ActiveAgent] = []
    private var agentTasks: [String: Task<Void, Never>] = [:]
    public var guiChatPrefs: GuiChatPrefsStore? { nil }

    public func stopStreaming() {
        streamTask?.cancel()
        isStreaming = false
    }

    public func addAgent(workspaceId: String, config: UserConfigSnapshot, workspaceStore: WorkspaceStore? = nil) {
        let ws = workspaceStore?.index?.workspaces.first(where: { $0.id == workspaceId })
        let name = ws?.name ?? workspaceId
        let model = ws?.config?.string(forKey: "llm_model") ?? config.defaultLlmProvider
        let avatar = ws?.avatarPath
        var agent = ActiveAgent(id: UUID().uuidString, workspaceId: workspaceId, status: .idle)
        agent.name = name
        agent.model = model
        agent.avatarPath = avatar
        activeAgents.append(agent)
    }

    public func removeAgent(agentId: String) {
        agentTasks[agentId]?.cancel()
        agentTasks.removeValue(forKey: agentId)
        activeAgents.removeAll { $0.id == agentId }
    }

    public func stopAgent(agentId: String) {
        agentTasks[agentId]?.cancel()
        agentTasks.removeValue(forKey: agentId)
        if let idx = activeAgents.firstIndex(where: { $0.id == agentId }) {
            activeAgents[idx].status = .idle
        }
    }

    public func sendToAgent(agentId: String, text: String, workspaceStore: WorkspaceStore, configStore: ConfigStore, guiChatPrefs: GuiChatPrefsStore?, selectedWorkspaceId: String?) {
        // Find the agent
        guard let agentIndex = activeAgents.firstIndex(where: { $0.id == agentId }) else { return }
        var agent = activeAgents[agentIndex]
        
        // Get workspace and config
        let wid = agent.workspaceId
        guard let ws = workspaceStore.index?.workspaces.first(where: { $0.id == wid }) else {
            agent.status = .error("Workspace not found")
            activeAgents[agentIndex] = agent
            return
        }
        
        // Load secrets
        let secrets: UserConfigSecrets
        do {
            secrets = try UserConfigLoader.loadSecretsWithKeychain()
        } catch {
            GrizzyClawLog.error("secrets load failed (sendToAgent): \(error.localizedDescription)")
            secrets = .empty
        }
        
        let cs = configStore
        cs.reload()
        let userSnap = cs.snapshot
        let routing = cs.routingExtras
        
        // Apply privacy filter
        let outboundText: String
        do {
            outboundText = try PrivacyFilter.applyForSend(
                text,
                settings: PrivacyFilterSettings(
                    enabled: userSnap.privacyFilterEnabled,
                    redactBeforeCloudSend: userSnap.privacyFilterRedactBeforeCloudSend,
                    failClosed: userSnap.privacyFilterFailClosed
                ),
                logContext: "multi_agent_chat"
            )
        } catch {
            agent.status = .error(Self.formatError(error))
            activeAgents[agentIndex] = agent
            return
        }
        
        // Add user message to agent's history
        agent.messages.append(ChatMessage(role: .user, content: outboundText))
        agent.status = .running
        activeAgents[agentIndex] = agent
        
        // Run the turn
        let task = Task {
            var transcript = agent.messages
            do {
                try await AgentTurnExecutor.runTurnOnMessages(
                    messages: &transcript,
                    sessionId: wid,
                    userSnap: userSnap,
                    routing: routing,
                    secrets: secrets,
                    workspace: ws,
                    guiLlmOverride: guiChatPrefs?.resolverLlmOverride(),
                    options: AgentTurnOptions(
                        maxToolRounds: 12,
                        toolGating: guiChatPrefs,
                        approvalSessionState: nil,
                        toolApprovalHandler: { _ in .approve },
                        onProviderStatus: { @Sendable text in
                            Task { @MainActor in
                                if let idx = self.activeAgents.firstIndex(where: { $0.id == agentId }) {
                                    self.activeAgents[idx].status = .running
                                }
                            }
                        }
                    ),
                    onAssistantToken: { _ in },
                    onAssistantMessageUpdated: { },
                    onMessagesUpdate: { @MainActor updated in
                        if let idx = self.activeAgents.firstIndex(where: { $0.id == agentId }) {
                            self.activeAgents[idx].messages = updated
                        }
                    }
                )
                
                // Update agent status to finished
                await MainActor.run {
                    if let idx = self.activeAgents.firstIndex(where: { $0.id == agentId }) {
                        self.activeAgents[idx].status = .finished
                    }
                }
            } catch is CancellationError {
                await MainActor.run {
                    if let idx = self.activeAgents.firstIndex(where: { $0.id == agentId }) {
                        self.activeAgents[idx].status = .idle
                    }
                }
            } catch {
                await MainActor.run {
                    if let idx = self.activeAgents.firstIndex(where: { $0.id == agentId }) {
                        self.activeAgents[idx].status = .error(Self.formatError(error))
                    }
                }
            }
        }
        agentTasks[agentId] = task
    }
}

/// Represents a single agent in a multi-agent swarm session.
public struct ActiveAgent: Identifiable, Sendable {
    public let id: String
    public let workspaceId: String
    public var name: String = "Agent"
    public var model: String = ""
    public var status: AgentStatus
    public var messages: [ChatMessage] = []
    public var isStreaming: Bool { status == .running }
    public var avatarPath: String?

    public enum AgentStatus: Sendable, Equatable {
        case idle
        case running
        case finished
        case error(String)
    }
}
