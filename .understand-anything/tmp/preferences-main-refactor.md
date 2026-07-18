# PreferencesMainView refactor plan

**Goal:** Keep `PreferencesMainView` as the single public `View` (its `init`,
`@State` backing, and `body` stay in place). Today the view holds **12 tab
content blocks** (LLM tab alone is ~430 lines, lines 230–662) plus daemon helpers,
telegram helpers, and a `randomToken` helper — all in one file. Extract each tab
into a focused private subview struct so no single type exceeds ~80 lines of
view-building code, and group the `@State` properties into logical clusters via a
`PreferencesViewState` struct (or comment-section groupings).

**Source:** `Sources/GrizzyClawUI/PreferencesMainView.swift` (1100 lines)
**No new files are created.** All new types are `private` and live in the same file.

---

## 1. New private types

### 1a. `PreferencesViewState` (replaces the @State block, lines 18–46)

Group the ~30 `@State` properties into a value type. The `llmFetch*` arrays,
`llmRefreshBusy`, `llmModelFetchAlert`, daemon-status, telegram-test, and MLX
fields all move in:

```swift
private struct PreferencesViewState {
    var selectedTab = 0
    var saveButtonTitle = "Save"
    var saveError: String?

    // LLM model fetch
    var llmRefreshBusy = false
    var llmFetchOllama: [String]?
    var llmFetchLmStudio: [String]?
    var llmFetchLmV1: [String]?
    var llmFetchOpenAI: [String]?
    var llmFetchAnthropic: [String]?
    var llmFetchOpenRouter: [String]?
    var llmFetchCursor: [String]?
    var llmFetchZen: [String]?
    var llmFetchOmlx: [String]?
    var llmFetchVmlx: [String]?
    #if arch(arm64)
    var llmFetchMLX: [String]?
    var mlxDownloadRepoID = ""
    var mlxPrefetchBusy = false
    #endif
    var llmModelFetchAlert: String?

    // Telegram test
    var telegramTesting = false
    var telegramTestMessage: String?

    // Daemon
    var daemonStatusText = "Checking…"
    var daemonGatewayHint = ""
    var daemonBusy = false
    var nativeDaemonRunning = false
    var daemonGatewayOK = false
    var daemonSocketPresent = false
}
```

The main view keeps:

```swift
@State private var ui = PreferencesViewState()
@State private var daemonTimer: Timer?
```

All `$selectedTab`, `$saveError`, `$llmFetchOllama`, … become `$ui.selectedTab`,
`$ui.saveError`, `$ui.llmFetchOllama`, … (value-type held in `@State`).

### 1b. Tab subview structs

Each `private var ...Tab: some View` (lines 230–1083) becomes a private `struct`.
Most tabs only need `doc:` plus the relevant `Binding`s / handlers. The LLM tab
is the biggest — it is split further (see 1c).

```swift
private struct PreferencesGeneralTab: View {
    let doc: ConfigYamlDocument
    var body: some View { /* General form — today lives in PreferencesGeneralForm */ }
}

private struct PreferencesTelegramTab: View {
    let doc: ConfigYamlDocument
    @Binding var ui: PreferencesViewState
    let onTest: () -> Void
    var body: some View { /* telegramTab, lines 706–725 */ }
}

private struct PreferencesWhatsAppTab: View {
    let doc: ConfigYamlDocument
    var body: some View { /* whatsappTab, lines 766–780 */ }
}

private struct PreferencesAppearanceTab: View {
    let doc: ConfigYamlDocument
    var body: some View { /* appearanceTab, lines 784–822 */ }
}

private struct PreferencesDaemonTab: View {
    @Binding var ui: PreferencesViewState
    let onStart: () -> Void
    let onStop: () -> Void
    let onOpenLog: () -> Void
    let doc: ConfigYamlDocument
    var body: some View { /* daemonTab, lines 826–869 */ }
}

private struct PreferencesPromptsTab: View {
    let doc: ConfigYamlDocument
    var body: some View { /* promptsTab, lines 940–963 */ }
}

// clawHubTab, mcpTab, swarmTab stay as thin wrappers:
private struct PreferencesClawHubTab: View {
    let doc: ConfigYamlDocument
    var body: some View { ClawHubPreferencesView(doc: doc) }
}
private struct PreferencesMCPTab: View {
    let doc: ConfigYamlDocument
    let guiChatPrefs: GuiChatPrefsStore
    var body: some View { MCPServersPreferencesView(doc: doc, guiChatPrefs: guiChatPrefs) }
}
private struct PreferencesSwarmTab: View {
    let workspaceStore: WorkspaceStore
    var body: some View { SwarmSetupPreferencesView(workspaceStore: workspaceStore) }
}

private struct PreferencesSecurityTab: View {
    let doc: ConfigYamlDocument
    let onGenerateKeys: () -> Void
    var body: some View { /* securityTab, lines 985–1010 */ }
}

private struct PreferencesIntegrationsTab: View {
    let doc: ConfigYamlDocument
    var body: some View { /* integrationsTab, lines 1020–1083 */ }
}
```

### 1c. LLM tab decomposition

The `llmTab` (lines 230–662) is far too large for one subview. Split it into one
subview **per provider section**, each taking `doc:` and the relevant
`$ui.llmFetch*`, `$ui.llmRefreshBusy`, `$ui.llmModelFetchAlert` bindings:

```swift
private struct PreferencesLLMTab: View {
    let doc: ConfigYamlDocument
    @Binding var ui: PreferencesViewState
    var body: some View {
        ScrollView {
            Form {
                PreferencesLLMOllamaSection(doc: doc, ui: $ui)
                PreferencesLLMLmStudioSection(doc: doc, ui: $ui)
                PreferencesLLMOmlxSection(doc: doc, ui: $ui)
                PreferencesLLMVmlxSection(doc: doc, ui: $ui)
                PreferencesLLMLmStudioV1Section(doc: doc, ui: $ui)
                PreferencesLLMOpenAISection(doc: doc, ui: $ui)
                PreferencesLLMAnthropicSection(doc: doc, ui: $ui)
                PreferencesLLMOpenRouterSection(doc: doc, ui: $ui)
                PreferencesLLMCursorSection(doc: doc, ui: $ui)
                PreferencesLLMOpenCodeZenSection(doc: doc, ui: $ui)
                #if arch(arm64)
                PreferencesLLMMLXSection(doc: doc, ui: $ui,
                    onPickDir: …, onPrefetch: …)
                #endif
                PreferencesLLMCustomSection(doc: doc, ui: $ui)
            }
            .formStyle(.grouped)
            .padding()
        }
    }
}

// each section: e.g.
private struct PreferencesLLMOllamaSection: View {
    let doc: ConfigYamlDocument
    @Binding var ui: PreferencesViewState
    var body: some View {
        Section("Ollama (Local)") { /* lines 233–260 */ }
    }
}
// … repeat for every provider block in llmtTab.
```

### 1d. Keep as-is (no change)

- `tabTitles` array, `headerBar`, `tabButtonGrid`, `footerBar`, `saveToDisk`.
- `randomToken()` (now private `static` on the main view or `PreferencesViewState`).
- `refreshDaemonStatus()`, `startDaemonCLI()`, `stopDaemonCLI()`.
- `testTelegram()` (telegram), `pickMLXModelsDirectory()`,
  `runMLXPrefetchFromPreferences()` (MLX, `#if arch(arm64)`).
- `preferencesThemeName`, `themePickerBinding` (theme accessors).
- `PreferencesTelegramSanitizer` (already a separate private enum at bottom).

---

## 2. New file structure (section order, top → bottom)

```
import AppKit … import SwiftUI                              (1–6)
struct PreferencesMainView: View {                         (9)
    @StateObject private var doc = ConfigYamlDocument()
    @ObservedObject var configStore / workspaceStore / guiChatPrefs
    @Environment(\.dismiss / \.openWindow)
    @State private var ui = PreferencesViewState()
    @State private var daemonTimer: Timer?
    let tabTitles = […]

    public init(configStore:workspaceStore:guiChatPrefs:) { (54)
        // unchanged
    }

    public var body: some View {                          (60)
        switch selectedTab {
        case 0: PreferencesGeneralTab(doc: doc)
        case 1: PreferencesLLMTab(doc: doc, ui: $ui)
        case 2: PreferencesTelegramTab(doc: doc, ui: $ui, onTest: testTelegram)
        case 3: PreferencesWhatsAppTab(doc: doc)
        case 4: PreferencesAppearanceTab(doc: doc)
        case 5: PreferencesDaemonTab(doc: doc, ui: $ui, onStart: startDaemonCLI, …)
        case 6: PreferencesPromptsTab(doc: doc)
        case 7: PreferencesClawHubTab(doc: doc)
        case 8: PreferencesMCPTab(doc: doc, guiChatPrefs: guiChatPrefs)
        case 9: PreferencesSwarmTab(workspaceStore: workspaceStore)
        case 10: PreferencesSecurityTab(doc: doc, onGenerateKeys: { … })
        case 11: PreferencesIntegrationsTab(doc: doc)
        default: EmptyView()
        }
    }

    private var preferencesThemeName: String { … }
    private var themePickerBinding: Binding<String> { … }
    private var headerBar: some View { … }
    private var tabButtonGrid: some View { … }
    private var footerBar: some View { … }
    private func saveToDisk(showSavedFeedback:) { … }

    // Helpers
    private func refreshDaemonStatus() { … }
    private func startDaemonCLI() { … }
    private func stopDaemonCLI() { … }
    private func testTelegram() { … }
    #if arch(arm64)
    private func pickMLXModelsDirectory() { … }
    private func runMLXPrefetchFromPreferences() async { … }
    #endif
    private static func randomToken() -> String { … }
}

// ── New private type ──
private struct PreferencesViewState { … }                  (NEW 1a)

// ── New private subview types ──
private struct PreferencesGeneralTab: View { … }           (NEW 1b)
private struct PreferencesLLMTab: View { … }               (NEW 1c)
private struct PreferencesLLMOllamaSection: View { … }
private struct PreferencesLLMLmStudioSection: View { … }
// … one section per provider …
private struct PreferencesTelegramTab: View { … }
private struct PreferencesWhatsAppTab: View { … }
private struct PreferencesAppearanceTab: View { … }
private struct PreferencesDaemonTab: View { … }
private struct PreferencesPromptsTab: View { … }
private struct PreferencesClawHubTab: View { … }
private struct PreferencesMCPTab: View { … }
private struct PreferencesSwarmTab: View { … }
private struct PreferencesSecurityTab: View { … }
private struct PreferencesIntegrationsTab: View { … }

private enum PreferencesTelegramSanitizer { … }            (unchanged)
```

---

## 3. Migration mechanics

1. **Add** `PreferencesViewState` (`1a`); replace the `@State` block (lines 18–46)
   with `@State private var ui = PreferencesViewState()` + `@State private var daemonTimer: Timer?`.
2. Rewrite `body`'s tab `switch` to instantiate subviews with `$ui` bindings.
3. Convert each `private var ...Tab` into its subview struct (`1b`); rewrite all
   `$selectedTab`, `$saveError`, `$llmFetch*`, `$telegramTestMessage`,
   `$daemon*` refs to `$ui.*`.
4. **Split** `llmTab` into `PreferencesLLMTab` + one section struct per provider
   (`1c`). The `LLMModelField(… isRefreshing: $llmRefreshBusy)` closures become
   `@Binding var ui` passed into each section.
5. The MLX `#if arch(arm64)` block's `runMLXPrefetchFromPreferences` closure is
   wired into `PreferencesLLMMLXSection`'s `onPrefetch:`; `pickMLXModelsDirectory`
   stays a main-view helper (it uses `NSOpenPanel`), passed as `onPickDir:`.
6. **Delete** the old `llmTab`, `telegramTab`, `whatsappTab`, `appearanceTab`,
   `daemonTab`, `promptsTab`, `securityTab`, `integrationsTab` computed
   properties.
7. `PreferencesTelegramSanitizer` stays at file scope (already separate).

> Behavior-preserving: no `doc` keys, themes, or daemon calls change. The
> `onAppear`/`onDisappear` daemon timer and the two `.alert` modifiers on `body`
> stay on the main view (they reference `ui.telegramTestMessage` /
> `ui.llmModelFetchAlert`). Verify tab switching + Save after refactor
> (`docs/ui-test-plan.md`).
