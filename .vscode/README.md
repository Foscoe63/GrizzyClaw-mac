# .vscode settings

## LM Studio canonical base URL

`lmstudio.baseUrl` (`http://192.168.1.176:1234/v1`) is the single canonical
base URL for LM Studio. All extensions that talk to LM Studio should migrate to
this key instead of their own `serverUrl` / `baseUrl` keys.

The following legacy keys were removed because they all pointed at the same
endpoint and duplicated `lmstudio.baseUrl`:

- `lmstudio.serverUrl`
- `lmstudio-copilot.serverUrl`
- `lmstudioCode.lmStudioBaseUrl`
- `lmstudioAssistant.baseUrl`
- `lmStudioCopilot.serverUrl`
- `vibecoding.hfAgentUrl`
- `vibecoding.lmStudioBaseUrl`
- `local.model.provider.serverUrl`

Per-extension model selection keys (`lmstudioCode.defaultModel`,
`lmstudioAssistant.model`, `lmStudioCopilot.model`, `vibecoding.lmStudioModel`,
`vibecoding.openaiModel`) are kept, as are the `vibecoding` provider/routing
keys (`vibecoding.provider`, `vibecoding.openaiBaseUrl`).
