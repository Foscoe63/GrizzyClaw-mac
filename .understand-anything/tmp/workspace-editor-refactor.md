# WorkspaceFullEditorView refactor plan

**Goal:** Keep `WorkspaceFullEditorView` as the single public `View` (its `init`,
`@State` backing, and `body` stay in place). Convert each tab's body content
into a focused private **subview struct** so no single type exceeds ~80 lines of
view-building code, and group the ~50 `@State` properties into a single
`WorkspaceEditorState` value type passed (or observed) where needed.

**Source:** `Sources/GrizzyClawUI/WorkspaceFullEditorView.swift` (1483 lines)
**No new files are created.** All new types are `private` and live in the same file.

---

## 1. New private types

### 1a. `WorkspaceEditorState` (replaces the @State block)

Move every `@State private var ...` (lines 68–158) **except** the SwiftUI-owned
view state (`showingSaveTemplateSheet`, `templateKeyDraft`, `saveError`,
`saveSuccessVisible`, `saveSuccessDismiss`) into a `struct`:

```swift
private struct WorkspaceEditorState {
    // Identity / General
    var name: String
    var description: String
    var icon: String
    var color: String
    var avatarPath: String
    // Work
    var chatMode: String
    var workFolderPath: String
    // LLM
    var llmProvider: String
    var llmModel: String
    var ollamaUrl: String
    var lmstudioUrl: String
    var lmstudioV1Url: String
    var omlxUrl: String
    var vmlxUrl: String
    var temperatureText: String
    var maxTokensText: String
    // Prompt
    var systemPrompt: String
    // Memory
    var memoryEnabled: Bool
    var memoryFile: String
    var maxContextLength: String
    var maxSessionMessages: String
    // Swarm / inter-agent
    var enableInterAgent: Bool
    var interAgentChannel: String
    var useSharedMemory: Bool
    var swarmAutoDelegate: Bool
    var swarmConsensus: Bool
    // Sub-agents
    var subagentsEnabled: Bool
    var subagentsMaxDepth: Int
    var subagentsMaxChildren: Int
    var subagentsRunTimeoutField: String
    // Proactivity
    var proactiveHabits: Bool
    var proactiveScreen: Bool
    var proactiveAutonomy: Bool
    var proactiveAutonomyIntervalMinutes: Int
    var proactiveFileTriggers: Bool
    var enableFolderWatchers: Bool
    // Safety
    var safetyContentFilter: Bool
    var autonomyLevel: String
    // Agents SDK
    var useAgentsSdk: Bool
    var agentsSdkMaxTurns: Int
    // API keys
    var apiKeyOpenAI: String
    var apiKeyAnthropic: String
    var apiKeyOpenRouter: String
    var apiKeyCursor: String
    var apiKeyOpenCodeZen: String
    var apiKeyLMStudio: String
    var apiKeyLMStudioV1: String
    var apiKeyOmlx: String
    var apiKeyVmlx: String
    // Tools / skills
    var enforceToolAllowlist: Bool
    var discoveredTools: [String: [MCPToolDescriptor]]
    var toolSwitchOn: [String: Bool]
    var expandedToolServers: Set<String>
    var toolsRefreshing: Bool
    var toolsDiscoveryMessage: String?
    var marketplaceEntries: [SkillMarketplaceEntry]
    var marketplaceLoadError: String?
    var workspaceSkillsOverrideEnabled: Bool
    var workspaceSkillIDs: [String]
    // Model fetch
    var availableModelsByProvider: [String: [ModelPickerModels.Row]]
    var llmModelsLoading: Bool
    var llmModelsMessage: String?
    var llmModelsMessageIsError: Bool
    // Benchmark
    var benchmarkBusy: Bool
    var benchmarkResult: String
}
```

The main view keeps:

```swift
@State private var editor = WorkspaceEditorState(/* from current init defaults */)
@State private var showingSaveTemplateSheet = false
@State private var templateKeyDraft = ""
@State private var saveError: String?
@State private var saveSuccessVisible = false
@State private var saveSuccessDismiss: Task<Void, Never>?
```

All existing references (`$name`, `$llmProvider`, `$apiKeyOpenAI`, etc.)
become `$editor.name`, `$editor.llmProvider`, `$editor.apiKeyOpenAI`. Because
`WorkspaceEditorState` is a value type held in `@State`, mutation still triggers
view updates. (Static helpers like `parseSubagentRunTimeoutSeconds` stay as
`static` methods on the main view or on the state struct.)

### 1b. Tab subview structs

For each tab that currently lives as a `private var ...Form: some View`
computed property, extract it into a private `struct` subview. The subview takes
`editor: Binding<WorkspaceEditorState>` plus any stores/handlers it needs.

```swift
private struct WorkspaceEditorGeneralTab: View {
    @Binding var editor: WorkspaceEditorState
    let onBrowseAvatar: () -> Void
    let onCopyShareLink: () -> Void
    var body: some View { /* today's generalForm body, lines 618–657 */ }
}

private struct WorkspaceEditorWorkTab: View {
    @Binding var editor: WorkspaceEditorState
    let onBrowseWorkFolder: () -> Void
    var body: some View { /* today's workForm body, lines 659–689 */ }
}

private struct WorkspaceEditorLLMTab: View {
    @Binding var editor: WorkspaceEditorState
    let configStore: ConfigStore
    let workspaceStore: WorkspaceStore
    let onRefreshModels: () -> Void
    let onSyncGlobalUrls: () -> Void
    var body: some View { /* today's llmForm body, lines 719–867 */ }
}

private struct WorkspaceEditorPromptTab: View {
    @Binding var editor: WorkspaceEditorState
    var body: some View { /* today's promptForm body, lines 885–900 */ }
}

private struct WorkspaceEditorApiKeysTab: View {
    @Binding var editor: WorkspaceEditorState
    var body: some View { /* today's apiKeysForm body, lines 902–923 */ }
}

private struct WorkspaceEditorSwarmTab: View {
    @Binding var editor: WorkspaceEditorState
    let onOpenFolderWatchers: () -> Void
    var body: some View { /* today's swarmForm body, lines 987–1112 */ }
}

private struct WorkspaceEditorMetricsTab: View {
    let workspace: WorkspaceRecord
    let workspaceStore: WorkspaceStore
    @Binding var benchmarkBusy: Bool
    @Binding var benchmarkResult: String
    let onRunBenchmark: () -> Void
    var body: some View { /* today's metricsForm body, lines 935–957 */ }
}
```

### 1c. Keep as-is (no change)

- `WorkspaceEditorMainTab`, `WorkspaceEditorAuxTab`, `WorkspaceEditorPane` enums.
- `titleHeader`, `actionFooter`, `workspaceTabBars`, `workspaceTabChip`, and the
  small helpers `defaultTemplateKey`, `duplicateFromFooter`, `commitSaveTemplate`,
  `runWorkspaceBenchmark`, `isMainTabSelected`, `isAuxTabSelected`, `apiKeyRow`,
  `metricsStatsContent`, `syncResolvedLmStudioURLsFromGlobal`, `browseAvatarPath`,
  `browseWorkFolder`, `copyWorkspaceShareLink`, `save`, `flashSaveSuccess`,
  `refreshWorkspaceModelList`, `refreshMcpTools`, `rebuildToolSwitches`,
  `parseSubagentRunTimeoutSeconds`.

---

## 2. New file structure (section order, top → bottom)

```
import AppKit … import UniformTypeIdentifiers            (1–6)
enum WorkspaceEditorMainTab                              (9–31)
enum WorkspaceEditorAuxTab                               (34–46)
enum WorkspaceEditorPane                                 (49–52)

// ── New private type ──
struct WorkspaceEditorState                              (NEW 1a)

struct WorkspaceFullEditorView: View {                  (55)
    // public props (workspace, defaults, onSave, onNavigateToWorkspaceId)
    // @ObservedObject stores
    @State private var editor = WorkspaceEditorState(…)
    @State private var saveError / saveSuccess* / template*
    @State private var showingSaveTemplateSheet / templateKeyDraft

    init(…) {                                            (159)
        // build editor = WorkspaceEditorState(…) from cfg
    }

    var body: some View {                                (306)
        // identical layout; tabContent switches to the new subviews
    }

    private var titleHeader: some View { … }             (378)
    private var actionFooter: some View { … }            (409)
    private func defaultTemplateKey(…) { … }
    private func duplicateFromFooter() { … }
    private func commitSaveTemplate() { … }
    private func runWorkspaceBenchmark() { … }
    private var workspaceTabBars: some View { … }
    private func isMainTabSelected / isAuxTabSelected { … }
    private func workspaceTabChip(…) { … }

    @ViewBuilder
    private var tabContent: some View {                  (582)
        switch selectedPane {
        case .main(.general):       WorkspaceEditorGeneralTab(…)
        case .main(.work):         WorkspaceEditorWorkTab(…)
        case .main(.llm):          WorkspaceEditorLLMTab(…)
        case .main(.prompt):       WorkspaceEditorPromptTab(…)
        case .main(.apiKeys):      WorkspaceEditorApiKeysTab(…)
        case .main(.swarm):        WorkspaceEditorSwarmTab(…)
        case .main(.metrics):      WorkspaceEditorMetricsTab(…)
        case .aux(.tools):         workspaceToolsSection
        case .aux(.skills):        WorkspaceSkillEditorSection(…)
        }
    }

    private var generalForm: some View { … }   // DEPRECATED → replaced by subview
    private var workForm: some View { … }      // DEPRECATED
    … (all old *Form vars deleted) …

    private var workspaceToolsSection: some View { … }    (1114)
    private func refreshWorkspaceModelList() async { … }  (1132)
    private func refreshMcpTools() { … }
    private func rebuildToolSwitches(cap:) { … }
    private func browseAvatarPath() { … }
    private func browseWorkFolder() { … }
    private func copyWorkspaceShareLink() { … }
    private static func parseSubagentRunTimeoutSeconds(_:) { … }
    private func save() { … }
    private func flashSaveSuccess() { … }
}

// ── New private subview types ──
private struct WorkspaceEditorGeneralTab: View { … }     (NEW 1b)
private struct WorkspaceEditorWorkTab: View { … }
private struct WorkspaceEditorLLMTab: View { … }
private struct WorkspaceEditorPromptTab: View { … }
private struct WorkspaceEditorApiKeysTab: View { … }
private struct WorkspaceEditorSwarmTab: View { … }
private struct WorkspaceEditorMetricsTab: View { … }
```

---

## 3. Migration mechanics

1. **Add** `WorkspaceEditorState` (`1a`) right after the `WorkspaceEditorPane`
   enum.
2. **Replace** the `@State` block (lines 68–158) with the single
   `@State private var editor` plus the 5 view-state `@State`s.
3. **Move** all initialization logic in `init` that sets `_name`, `_description`,
   … into a single `WorkspaceEditorState(initialValueFrom cfg: configStore:)` or
   just inline `editor = WorkspaceEditorState(name: …, description: …, …)` inside
   `init`. (Keep the `OpenAICompatBaseURLResolution` / clamping helpers.)
4. **Convert** each `*Form` computed property into its corresponding subview
   struct (`1b`); rewrite `$name`, `$llmProvider`, … as `$editor.name`,
   `$editor.llmProvider`, …; pass closures/handlers for actions that touch
   `workspaceStore` / `configStore` / `chatSession` or external panels.
5. **Update** `tabContent` to instantiate the subviews with `$editor` bindings.
6. **Delete** the old `generalForm` / `workForm` / `llmForm` / `promptForm` /
   `apiKeysForm` / `swarmForm` / `metricsForm` computed properties.
7. Keep `metricsStatsContent` and `apiKeyRow` as private helpers used by the
   `WorkspaceEditorMetricsTab` / `WorkspaceEditorApiKeysTab` subviews (either as
   `static` or as file-private helper funcs).

> Note: This is a mechanical, behavior-preserving refactor. No control flow or
> persisted-config keys change — `save()` still builds the identical `patch`
> dictionary (lines 1354–1452), now reading from `editor.*`. Test the save
> round-trip after the change (see `docs/ui-test-plan.md`, workspace editor
> scenarios).
