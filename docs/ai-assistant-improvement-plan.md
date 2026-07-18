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

## Gap Analysis vs Leading Assistants

### Chat UX
- No per-message edit/regenerate/branch
- No code block affordances (syntax highlight, copy fence, run inline)
- No artifacts/downloadables tied to messages
- Multimodal input exists in UI but is not wired to the model
- Voice input disabled; only TTS output

### Agent Runtime
- Swarm/sub-agents are config-only natively; execution is in Python daemon
- Text-based TOOL_CALL instead of native function calling
- No runtime tool approval UX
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
- Anthropic lacks extended thinking, prompt caching, native tool use
- No token/cost telemetry per message

## Prioritized Roadmap

### P0 — Modern Chat UX (2-4 weeks)
1. Per-message actions: edit user turn, regenerate assistant, branch conversation
2. Code block rendering: syntax highlight, per-fence copy, run-in-chat
3. Wire multimodal input: send images/files to model context (OpenAI, Anthropic, MLX)
4. Enable voice input via macOS Speech Recognition

### P1 — Native Agent Runtime (4-8 weeks)
5. Replace text TOOL_CALL with provider-native function calling (OpenAI tools, Anthropic tool_use, MLX tool templates)
6. Add runtime tool approval prompts (approve/deny per call)
7. Migrate swarm/sub-agent execution from Python daemon to Swift (Leader/consensus/sub-agent runtime)
8. Add reasoning/thinking display for extended-thinking providers

### P2 — Memory & Personalization (2-4 weeks)
9. Memory editor: edit, recategorize, add, search, pin
10. Semantic memory search using vec_memory
11. Cross-workspace memory browser
12. Memory dedupe/merge UI

### P3 — Artifacts & Canvas (2-4 weeks)
13. Render A2UI into interactive cards/diagrams (not raw JSON)
14. Message-linked artifacts: per-response artifact panel with download/iterate
15. HTML/markdown preview pane for generated content

### P4 — Control Plane & Integrations (2-3 weeks)
16. Harden WebSocket: continuation frames, ping/pong, binary
17. Documented REST API: send message, list workspaces, query memory, manage tools
18. Add more LLM providers: Gemini, Azure OpenAI, Bedrock, xAI/Grok, DeepSeek

### P5 — Plugin Execution & Skills (3-5 weeks)
19. Sandboxed macOS plugin execution for Osaurus .dylib/CLI capabilities
20. In-app skill editor with versioning/updates
21. Skill marketplace with ratings/install counts

### P6 — Observability & Telemetry (1-2 weeks)
22. Per-message token counts and cost estimates
23. Usage dashboard with provider/model breakdown
24. Structured logging to file (already uses os.Logger; add export)

## Execution Principles
- Keep SwiftUI shell thin; put agent runtime in GrizzyClawAgent
- Maintain Python interoperability during migration (shared ~/.grizzyclaw/ formats)
- Add one feature at a time with tests in GrizzyClawUITests
- Use feature flags in config.yaml for gradual rollout
- Prioritize privacy: local-first, on-device when possible, redact secrets from logs
