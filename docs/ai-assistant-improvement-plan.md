# AI Assistant Improvement Plan

## Vision
Make GrizzyClaw-mac the best native macOS AI assistant: private by default, local-first, with world-class agent runtime, modern chat UX, and deep macOS integration.

## Current Strengths (protect these)
- Native SwiftUI app with strong module boundaries
- Local/on-device inference (MLX, Ollama, LM Studio)
- Broad provider coverage (OpenAI-compat locals + cloud: OpenAI, Anthropic, Gemini, Azure, Bedrock regional OpenAI-compat / SigV4, xAI, DeepSeek, OpenRouter, Cursor, Zen)
- Rich automation: cron, folder watchers, triggers, webhooks
- MCP client with Python fallback
- Native Application Support data home (legacy `~/.grizzyclaw` migrated once)

## Recently shipped (native Mac chat)

### P0 — Modern Chat UX
- **Done:** Per-message edit and regenerate assistant responses
- **Done:** Code block rendering with copy and inline Run
- **Done:** Multimodal images wired to OpenAI-compatible, Anthropic, and MLX providers; vision model gating; composer and bubble thumbnails
- **Done:** Voice input via macOS Speech Recognition
- **Done:** Session persistence for `image_paths` on user turns (backward compatible with legacy session JSON)
- **Done:** Branch conversation from any user/assistant message (archives full thread, continues from prefix)
- **Done:** Searchable Preferences (⌘F / search field jumps to matching tabs)
- **Done:** First-run local-model setup wizard (provider → model → test)
- **Done:** MLX download/load progress in the chat status line
- **Done:** Message-linked artifacts: fenced code/HTML/A2UI extraction, `share_artifact` disk write, preview/download chips, session persistence

### P1 — Native Agent Runtime
- **Done:** Provider-native function calling for OpenAI-compatible APIs (including Ollama `/v1/chat/completions` `tools`), Anthropic (`tools` / `tool_use`), MLX ChatSession, and LM Studio v1 (`/api/v1/chat` tools + `tool_call.*` SSE); text `TOOL_CALL` remains a fallback when native tools are off
- **Done:** Runtime tool approval UX for gated tools (mac-shell); `exec_safe_commands_skip_approval` read from `config.yaml`
- **Done:** Per-message token/cost telemetry on assistant bubbles
- **Done:** LM Studio v1 multimodal image payloads (`type: image` + `data_url`)
- **Done:** Reasoning/thinking display (LM Studio `reasoning.delta`, Anthropic `thinking_delta`, OpenAI `reasoning_content`)
- **Done:** MLX ChatSession native tool templates (`tools` + `streamDetails` tool calls)
- **Done:** Native swarm/sub-agent execution (`@mention` auto-delegate + `spawn_subagent` registry, Multi-Agent tab, consensus synthesis)
- **Done:** Semantic memory search via `memory_embeddings` when `embedding_model` is set (Ollama / OpenAI-compat / LM Studio)

## Gap Analysis vs Leading Assistants

### Chat UX
- Branch conversation, artifacts/downloadables, and Preferences search are shipped

### Agent Runtime
- Ollama native `tools` via OpenAI-compat `/v1/chat/completions` (text TOOL_CALL only when native FC is disabled)

### Memory
- Hybrid identity/pinned + FTS5 + NSW vector index + RRF
- Cross-workspace browser, pin, and dedupe/merge shipped

### Control Plane
- Gateway WS: text, binary, continuation, ping/pong, close
- REST: `/health`, `/doctor`, `/v1/workspaces`, `/v1/memory`, `/v1/tools`, `/v1/chat` (see `docs/rest-api.md`)

### Plugins & Skills
- Sandboxed CLI / `.dylib` plugins via embedded `Contents/Helpers/GrizzyClawCLI`
- Skill marketplace: remote catalog, auth token, ratings/installs API, `download_url` SKILL.md install

### Providers
- First-class Gemini, Azure OpenAI, Bedrock ConverseStream (SigV4 / Bearer) + optional OpenAI-compat proxy, xAI/Grok, DeepSeek
- Anthropic prompt caching via `anthropic_prompt_caching`

## Prioritized Roadmap

### P0 — Modern Chat UX (remaining)
1. ~~Branch conversation from any message~~ (shipped)
2. ~~Message-linked artifacts and downloadables~~ (shipped)

### P1 — Native Agent Runtime (remaining)
3. ~~MLX ChatSession native tool templates~~ (shipped)
4. ~~LM Studio v1 multimodal image support~~ (shipped)
5. ~~Migrate swarm/sub-agent execution from Python daemon to Swift~~ (shipped; consensus shipped)
6. ~~Reasoning/thinking display for extended-thinking providers~~ (shipped)
7. ~~LM Studio v1 native tools~~ (shipped)

### P2 — Memory & Personalization
7. ~~Memory editor: edit, recategorize, add, search, pin~~ (shipped)
8. ~~Semantic memory search using vec_memory~~ (FTS5 + embedding cosine + RRF; LIKE remains fallback)
9. ~~Cross-workspace memory browser~~ (shipped)
10. ~~Memory dedupe/merge UI~~ (shipped)

### P3 — Artifacts & Canvas
11. ~~Render A2UI into interactive cards/diagrams~~ (native SwiftUI cards/tables/charts/forms/buttons/canvas + HTML preview)
12. ~~Message-linked artifacts: per-response artifact panel with download/iterate~~ (shipped)
13. ~~HTML/markdown preview pane for generated content~~ (shipped)

### P4 — Control Plane & Integrations
14. ~~Harden WebSocket: continuation frames, ping/pong, binary~~ (shipped)
15. ~~Documented REST API: send message, list workspaces, query memory, manage tools~~ (`POST /v1/chat` executes when the daemon handler is registered)
16. ~~Add more LLM providers: Gemini, Azure OpenAI, Bedrock, xAI/Grok, DeepSeek~~ (Bedrock: regional OpenAI-compat Bearer or IAM SigV4; optional proxy URL)

### P5 — Plugin Execution & Skills
17. ~~Sandboxed macOS plugin execution for Osaurus CLI capabilities~~ (CLI sandbox + `.dylib` via `GrizzyClawCLI plugin-host` child process)
18. ~~In-app skill editor with versioning/updates~~ (shipped)
19. ~~Skill marketplace with ratings/install counts~~ (remote catalog URL + local overlay stats)

### P6 — Observability & Telemetry
20. ~~Per-message token counts and cost estimates~~ (shipped)
21. ~~Usage dashboard with provider/model breakdown~~ (`usage.jsonl` + Usage window)
22. ~~Structured logging to file~~ (`~/.grizzyclaw/logs/grizzyclaw.log` + Export logs)

## Execution Principles
- Keep SwiftUI shell thin; put agent runtime in GrizzyClawAgent
- Maintain Python interoperability during migration (shared ~/.grizzyclaw/ formats)
- Add one feature at a time with tests in GrizzyClawCoreTests / GrizzyClawAgentTests
- Use feature flags in config.yaml for gradual rollout
- Prioritize privacy: local-first, on-device when possible, redact secrets from logs
