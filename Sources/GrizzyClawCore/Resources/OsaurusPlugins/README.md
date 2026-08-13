# Osaurus plugin manifests (bundled)

JSON files in this directory are copied from the upstream
[osaurus-tools `plugins/`](https://github.com/osaurus-ai/osaurus-tools/tree/master/plugins)
(MIT). They describe **Osaurus central-registry** plugins (tool names, descriptions, release artifacts).

GrizzyClaw-Air registers each manifest’s `capabilities.tools` as synthetic MCP servers named
`plugin_id` (for example `osaurus.time`) so models see the same surface area as the registry.
Bundled tools run as Swift implementations. Additional CLI plugins can be dropped in
the app plugins folder and run in a temp-directory sandbox. `.dylib` plugins are loaded in a
**child process** via embedded `Contents/Helpers/GrizzyClawCLI plugin-host` (C ABI `grizzyclaw_plugin_invoke`), never
`dlopen`'d inside the GUI app. Set `GRIZZY_PLUGIN_HOST` if the helper is missing.
