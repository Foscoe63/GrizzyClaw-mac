# AI Assistant Improvement Plan

## Vision
Make GrizzyClaw-mac the best native macOS AI assistant: private by default, local-first, with world-class agent runtime, modern chat UX, and deep macOS integration.

## Current Strengths (protect these)
- Native SwiftUI app with strong module boundaries
- Local/on-device inference (MLX, Ollama, LM Studio)
- Broad provider coverage (13 providers)
- Rich automation: cron, folder watchers, triggers, webhooks
- MCP client with Python fallback
- Shared data layout with Python app for migration safety

## Recently shipped (native Mac chat)

### P0 — Modern Chat UX
- **Done:** Per-message edit and regenerate assistant responses
- **Done:** Code block rendering with copy and inline Run
- **Done:** Multimodal images wired to OpenAI-compatible, Anthropic, and MLX providers; vision model gating; composer and bubble thumbnails
- **Done:** Voice input via macOS Speech Recognition
- **Done:** Session persistence for `image_paths` on user turns (backward compatible with legacy session JSON)
- **Remaining:** Branch conversation; artifacts/downloadables tied to messages

### P1 — Native Agent Runtime
- **Done:** Provider-native function calling for OpenAI-compatible APIs and Anthropic (`tools` / `tool_use`); text `TOOL_CALL` fallback for Ollama / LM Studio v1 / MLX
- **Done:** Runtime tool approval UX for gated tools (mac-shell); `exec_safe_commands_skip_approval` read from `config.yaml`
- **Done:** Per-message token/cost telemetry on assistant bubbles
- **Remaining:** MLX ChatSession tool templates; LM Studio v1 multimodal; swarm/sub-agent execution in Swift; reasoning/thinking display

## Gap Analysis vs Leading Assistants

### Chat UX
- No branch conversation
- No artifacts/downloadables tied to messages

### Agent Runtime
- Swarm/sub-agents are config-only natively; execution is in Python daemon
- MLX and LM Studio v1 still use text TOOL_CALL (no native tool API yet)
- No reasoning/thinking display

### Memory
- Read/delete/export only; no edit, recategorize, add, or search
- vec_memory exists but is unused in Swift UI
- No cross-workspace memory browser

### Control Plane
- Hand-rolled WS server (text opcode only, no continuation/ping)
- Thin REST surface (/health, /doctor)
- No documented API for chat/workspaces/memory/tools

### Plugins & Skills
- Osaurus .dylib plugins are guidance-only on Mac
- CLIAnything skills assume external CLIs
- No in-app skill editor or update flow

### Providers
- No Gemini, Azure OpenAI, Bedrock, Cohere, xAI/Grok, DeepSeek first-class
- Anthropic lacks extended thinking and prompt caching
- LM Studio v1 lacks multimodal image payloads

## Prioritized Roadmap

### P0 — Modern Chat UX (remaining)
1. Branch conversation from any message
2. Message-linked artifacts and downloadables

### P1 — Native Agent Runtime (remaining)
3. MLX ChatSession native tool templates
4. LM Studio v1 multimodal image support
5. Migrate swarm/sub-agent execution from Python daemon to Swift
6. Reasoning/thinking display for extended-thinking providers

### P2 — Memory & Personalization (2-4 weeks)
7. Memory editor: edit, recategorize, add, search, pin
8. Semantic memory search using vec_memory
9. Cross-workspace memory browser
10. Memory dedupe/merge UI

### P3 — Artifacts & Canvas (2-4 weeks)
11. Render A2UI into interactive cards/diagrams (not raw JSON)
12. Message-linked artifacts: per-response artifact panel with download/iterate
13. HTML/markdown preview pane for generated content

### P4 — Control Plane & Integrations (2-3 weeks)
14. Harden WebSocket: continuation frames, ping/pong, binary
15. Documented REST API: send message, list workspaces, query memory, manage tools
16. Add more LLM providers: Gemini, Azure OpenAI, Bedrock, xAI/Grok, DeepSeek

### P5 — Plugin Execution & Skills (3-5 weeks)
17. Sandboxed macOS plugin execution for Osaurus .dylib/CLI capabilities
18. In-app skill editor with versioning/updates
19. Skill marketplace with ratings/install counts

### P6 — Observability & Telemetry (mostly done)
20. ~~Per-message token counts and cost estimates~~ (shipped)
21. Usage dashboard with provider/model breakdown (partial)
22. Structured logging to file (already uses os.Logger; add export)

## Execution Principles
- Keep SwiftUI shell thin; put agent runtime in GrizzyClawAgent
- Maintain Python interoperability during migration (shared ~/.grizzyclaw/ formats)
- Add one feature at a time with tests in GrizzyClawCoreTests / GrizzyClawAgentTests
- Use feature flags in config.yaml for gradual rollout
- Prioritize privacy: local-first, on-device when possible, redact secrets from logs
