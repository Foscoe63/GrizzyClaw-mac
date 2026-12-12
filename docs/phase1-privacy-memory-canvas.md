# Phase 1 Implementation Summary — Privacy, Memory, and Visual Canvas

This document summarizes the Phase 1 additions to GrizzyClaw-mac based on analysis of Osaurus, Hermes Agent, and OpenClaw.

## Files Added

### `Sources/GrizzyClawAgent/PrivacyFilter.swift`
On-device PII detection and redaction system.

- Regex-based detection for: email, phone, credit cards, SSN, IP address, address, API keys, bearer tokens, passwords, date of birth
- Confidence scoring per detection
- Deduplication of overlapping matches
- Configurable via `PrivacyFilterSettings` (enabled types, minimum confidence, fail-closed)
- Integrated into `AgentTurnExecutor.runTurn()` to redact user messages before sending to cloud providers

### `Sources/GrizzyClawAgent/A2UIRenderer.swift`
Generates interactive HTML/CSS/JS renderings from A2UI JSON payloads.

- Parses JSON arrays or single objects inside `jsStringLiteral`-escaped templates
- Renders title/body cards in a responsive grid
- Fallback HTML generation with proper escaping

### `Sources/GrizzyClawCore/GrizzyClawMemory.swift`
3-layer hybrid memory system replacing simple SQLite row storage.

- `MemoryLayer`: identity / pinned / episode
- `MemoryFact`: rich metadata including tags, salience, access tracking, workspace/channel scoping
- `HybridMemoryStore`: SQLite-backed store with automatic schema migration, upserts, list/search
- `MemorySummary`: counts by layer, category, top tags, recent facts, pending compaction
- `MemorySalienceScorer`: rule-based salience from content keywords, length, context, and layer
- `MemoryCompactor`: removes stale low-salience episodes older than 7 days, preserves identity/pinned

### `Sources/GrizzyClawCore/CanvasRowRelay.swift`
Shared relay type for WebSocket canvas updates.

### `Sources/GrizzyClawCore/CanvasWebSocketFrameParser.swift`
Parses and encodes `canvas_update` frames over the native gateway WebSocket.

### `Sources/GrizzyClawCore/CanvasPythonGatewayBridge.swift`
Python-to-Swift bridge using append-only JSON files under `~/.grizzyclaw/canvas_relay/`.

### `Sources/GrizzyClawUI/A2UIWebView.swift`
SwiftUI `NSViewRepresentable` wrapping WKWebView for A2UI rendering.

### `Sources/GrizzyClawUI/CanvasGatewayBridge.swift`
Relays WebSocket canvas updates into local row state.

## Files Modified

### `Sources/GrizzyClawUI/AgentTurnExecutor.swift`
Wires privacy filtering into the chat send path:

```swift
if userSnap.privacyFilterEnabled {
    let r = PrivacyFilter.redact(userMessage, settings: Self.privacySettings(from: userSnap))
    PrivacyFilterLogger.log(r, context: "run_turn_user_message")
    redactedUserMessage = r.redactedText
}
```

### `Sources/GrizzyClawUI/VisualCanvasView.swift`
Replaced raw A2UI JSON text view with `A2UIWebView` renderer.

### `Sources/GrizzyClawUI/MemoryMainView.swift`
Added hybrid memory panel with:

- Layer selector (Identity / Pinned / Episode)
- Search query across memory facts
- Result rows with match score and reason
- Summary statistics via `MemorySummary`

### `Sources/GrizzyClawCore/UserConfigSnapshot.swift`
Added privacy filter settings:

- `privacyFilterEnabled`
- `privacyFilterRedactBeforeCloudSend`
- `privacyFilterFailClosed`

### `Sources/GrizzyClawUI/PreferencesMainView.swift`
Added Privacy Filter section under Security tab with toggles for PII redaction behavior.

### `Sources/GrizzyClawCore/Daemon/GrizzyClawGatewayMessageRouter.swift`
Added `canvas_update` handler returning `received_rows` and `accepted` counts.

### `README.md`
Documented Privacy Filter, Hybrid Memory System, and Visual Canvas capabilities.

## Tests Added

### `Tests/GrizzyClawAgentTests/PrivacyFilterTests.swift`
Covers email/phone/SSN/credit card/API key/IP redaction, custom settings, duplicate dedup, and helpers.

### `Tests/GrizzyClawAgentTests/A2UIRendererTests.swift`
Covers HTML generation, invalid JSON fallback, and HTML escaping.

### `Tests/GrizzyClawCoreTests/HybridMemoryStoreTests.swift`
Covers store/list/summary/search, salience scoring, and compaction skipping fresh entries.

## Design Decisions

- **Privacy**: Regex-based classifier chosen over MLX to avoid forced cloud dependency; fail-closed by default.
- **Memory**: Keep legacy `memory_items` table untouched; `memory_hybrid` is additive and backward-compatible.
- **Canvas**: Reuse existing WebSocket server frame parser rather than adding a second listener.
- **Bridge**: Use disk-based relay files so the existing GrizzyClaw daemon event loop remains single-architecture; no SwiftNIO changes required.

## Next Steps

1. Run `swift build` and fix any import/order issues surfaced by compiler.
2. Harden `CanvasRowRelay` auth/validation for public-loopback server mode.
3. Surface `PrivacyFilterLogger` events in Preferences.
4. Connect `A2UIRenderer` into `ChatPane` so assistant bubbles can auto-open the Visual Canvas window when a2ui is detected.
