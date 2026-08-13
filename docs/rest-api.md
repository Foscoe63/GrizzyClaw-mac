# GrizzyClaw Control REST API

Loopback-only HTTP surface served by `GrizzyClawControlHTTPServer` (default `127.0.0.1`, see `GrizzyClawRuntimeConstants.controlHTTPPort`). There is no remote tunnel.

OpenAPI summary: `GET /v1` or `GET /v1/openapi.json`.

## Endpoints

| Method | Path | Description |
|---|---|---|
| GET | `/health` | Liveness `{ "status": "ok", "service": "grizzyclaw" }` |
| GET | `/doctor` | Local diagnostics JSON |
| GET | `/v1/workspaces` | List workspaces from `~/.grizzyclaw/workspaces.json` |
| GET | `/v1/memory?workspace_id=&q=&user_id=` | Query `memory_items` for a workspace (`q` optional LIKE search) |
| GET | `/v1/tools` | Built-in Osaurus-parity tool names |
| POST | `/v1/chat` | Accepted (`202`) with body `{ "workspace_id", "message", "user_id?" }`. Live chat still uses the gateway WebSocket `sessions_send` (or a registered `GrizzyClawControlAPI.setChatHandler`). |

## Chat via gateway

WebSocket `ws://127.0.0.1:<gatewayPort>` supports text, binary (UTF-8 JSON), continuation frames, ping/pong, and close. Send:

```json
{ "type": "sessions_send", "session_id": "<workspace_id>", "user_id": "gui_user", "message": "Hello" }
```

Optional `gateway_auth_token` in `config.yaml` is required when set.
