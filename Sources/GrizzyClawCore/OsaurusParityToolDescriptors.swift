import Foundation

/// OpenAI-style tool schemas for Osaurus `ToolRegistry` built-ins, exposed on the synthetic `grizzyclaw` MCP server.
public enum OsaurusParityToolDescriptors {
    public static let tools: [MCPToolsDiscoveryResult.InternalTool] = [
        .init(
            server: "grizzyclaw",
            name: "todo",
            description:
                "Write or replace the current task checklist (markdown with `- [ ]` / `- [x]` items). Use for multi-step tasks.",
            inputSchema: .object([
                "type": .string("object"),
                "additionalProperties": .bool(false),
                "properties": .object([
                    "markdown": .object([
                        "type": .string("string"),
                        "description": .string("Full markdown checklist; each line starts with `- [ ]` or `- [x]`."),
                    ]),
                ]),
                "required": .array([.string("markdown")]),
            ])
        ),
        .init(
            server: "grizzyclaw",
            name: "complete",
            description:
                "End the current task with a one-paragraph summary. Include WHAT you did and HOW you verified it (command, file, URL). Vague one-word summaries are rejected.",
            inputSchema: .object([
                "type": .string("object"),
                "additionalProperties": .bool(false),
                "properties": .object([
                    "summary": .object([
                        "type": .string("string"),
                        "description": .string(
                            "What you did + how you verified, in one paragraph (minimum ~30 meaningful characters). Not a placeholder like \"done\"."
                        ),
                    ]),
                ]),
                "required": .array([.string("summary")]),
            ])
        ),
        .init(
            server: "grizzyclaw",
            name: "clarify",
            description:
                "Pause and ask the user a blocking question when guessing would likely be wrong. For finite choices (≤6 short labels), pass `options` so the user can tap an answer.",
            inputSchema: .object([
                "type": .string("object"),
                "additionalProperties": .bool(false),
                "properties": .object([
                    "question": .object([
                        "type": .string("string"),
                        "description": .string("Specific, concrete question (avoid vague \"what would you like?\")."),
                    ]),
                    "options": .object([
                        "type": .string("array"),
                        "items": .object(["type": .string("string")]),
                        "description": .string("Optional ≤6 choices, each ≤80 chars; shown in the transcript."),
                    ]),
                    "allowMultiple": .object([
                        "type": .string("boolean"),
                        "description": .string("When true with `options`, user may pick more than one. Default false."),
                    ]),
                ]),
                "required": .array([.string("question")]),
            ])
        ),
        .init(
            server: "grizzyclaw",
            name: "share_artifact",
            description:
                "Save a deliverable and attach it to the chat as a previewable / downloadable artifact card.",
            inputSchema: .object([
                "type": .string("object"),
                "additionalProperties": .bool(false),
                "properties": .object([
                    "path": .object(["type": .string("string")]),
                    "content": .object(["type": .string("string")]),
                    "filename": .object(["type": .string("string")]),
                    "description": .object(["type": .string("string")]),
                ]),
                "required": .array([]),
            ])
        ),
        .init(
            server: "grizzyclaw",
            name: "render_chart",
            description:
                "Build chart data from tabular input (CSV/TSV/JSON array of objects). Returns the same ---CHART_START--- JSON block as Osaurus for UI layers that parse it; otherwise the model can read the spec from the transcript.",
            inputSchema: .object([
                "type": .string("object"),
                "required": .array([.string("data"), .string("chartType"), .string("series")]),
                "properties": .object([
                    "data": .object([
                        "type": .string("string"),
                        "description": .string("Raw file content (CSV, TSV, or JSON array of objects)."),
                    ]),
                    "format": .object([
                        "type": .string("string"),
                        "description": .string("File format: csv, tsv, or json."),
                        "enum": .array([.string("csv"), .string("tsv"), .string("json")]),
                    ]),
                    "chartType": .object([
                        "type": .string("string"),
                        "description": .string("Chart type (strict enum)."),
                        "enum": .array([
                            .string("column"), .string("bar"), .string("line"), .string("spline"),
                            .string("area"), .string("areaspline"), .string("pie"), .string("scatter"),
                            .string("bubble"), .string("gauge"), .string("waterfall"), .string("boxplot"),
                        ]),
                    ]),
                    "xColumn": .object([
                        "type": .string("string"),
                        "description": .string("Column name for x-axis labels / categories."),
                    ]),
                    "series": .object([
                        "type": .string("array"),
                        "items": .object(["type": .string("string")]),
                        "description": .string("Column names to plot as numeric series."),
                    ]),
                    "title": .object([
                        "type": .string("string"),
                        "description": .string("Chart title."),
                    ]),
                    "tooltipSuffix": .object([
                        "type": .string("string"),
                        "description": .string("Unit suffix for tooltips (e.g. USD, %, ms)."),
                    ]),
                ]),
            ])
        ),
        .init(
            server: "grizzyclaw",
            name: "methods_save",
            description:
                "Create a reusable method (procedure) from text. Persists to local JSON in the Grizzy user data directory.",
            inputSchema: .object([
                "type": .string("object"),
                "additionalProperties": .bool(false),
                "properties": .object([
                    "name": .object(["type": .string("string")]),
                    "description": .object(["type": .string("string")]),
                    "trigger_text": .object(["type": .string("string")]),
                    "body": .object(["type": .string("string")]),
                ]),
                "required": .array([.string("name"), .string("description"), .string("body")]),
            ])
        ),
        .init(
            server: "grizzyclaw",
            name: "methods_report",
            description: "Report whether a saved method helped (loaded/succeeded/failed).",
            inputSchema: .object([
                "type": .string("object"),
                "additionalProperties": .bool(false),
                "properties": .object([
                    "method_id": .object(["type": .string("string")]),
                    "outcome": .object([
                        "type": .string("string"),
                        "enum": .array([.string("loaded"), .string("succeeded"), .string("failed")]),
                    ]),
                    "notes": .object(["type": .string("string")]),
                ]),
                "required": .array([.string("method_id"), .string("outcome")]),
            ])
        ),
        .init(
            server: "grizzyclaw",
            name: "memory_search_working",
            description: "Search locally pinned working-memory facts (JSON store under ~/.grizzyclaw/osaurus_parity/).",
            inputSchema: .object([
                "type": .string("object"),
                "additionalProperties": .bool(false),
                "properties": .object([
                    "query": .object(["type": .string("string")]),
                    "top_k": .object(["type": .string("integer")]),
                ]),
                "required": .array([.string("query")]),
            ])
        ),
        .init(
            server: "grizzyclaw",
            name: "memory_search_conversations",
            description: "Search saved chat transcripts (assistant/user turns) for the current machine.",
            inputSchema: .object([
                "type": .string("object"),
                "additionalProperties": .bool(false),
                "properties": .object([
                    "query": .object(["type": .string("string")]),
                    "top_k": .object(["type": .string("integer")]),
                ]),
                "required": .array([.string("query")]),
            ])
        ),
        .init(
            server: "grizzyclaw",
            name: "memory_search_summaries",
            description: "Search assistant turns in transcripts as a lightweight stand-in for episodic summaries.",
            inputSchema: .object([
                "type": .string("object"),
                "additionalProperties": .bool(false),
                "properties": .object([
                    "query": .object(["type": .string("string")]),
                    "top_k": .object(["type": .string("integer")]),
                ]),
                "required": .array([.string("query")]),
            ])
        ),
        .init(
            server: "grizzyclaw",
            name: "memory_search_graph",
            description: "Graph memory search (stub): returns an empty adjacency list until a graph store exists.",
            inputSchema: .object([
                "type": .string("object"),
                "additionalProperties": .bool(false),
                "properties": .object([
                    "query": .object(["type": .string("string")]),
                    "top_k": .object(["type": .string("integer")]),
                ]),
                "required": .array([.string("query")]),
            ])
        ),
        .init(
            server: "grizzyclaw",
            name: "spawn_subagent",
            description:
                "Spawn a specialist workspace as a sub-agent (Orchestrator delegation). "
                + "Pass `target_workspace` (id or name from the spawn allow-list) to pick the child; "
                + "defaults to the current workspace if it is spawnable. "
                + "Set `wait` true to join the child's reply in this turn. "
                + "Respects Orchestrator permission, spawn pool, RAM-safety preflight, and child budgets.",
            inputSchema: .object([
                "type": .string("object"),
                "properties": .object([
                    "prompt": .object(["type": .string("string")]),
                    "title": .object(["type": .string("string")]),
                    "mode": .object([
                        "type": .string("string"),
                        "enum": .array([.string("chat"), .string("work")]),
                    ]),
                    "target_workspace": .object([
                        "type": .string("string"),
                        "description": .string("Workspace id or name from the Orchestrator spawn allow-list."),
                    ]),
                    "wait": .object([
                        "type": .string("boolean"),
                        "description": .string("When true, wait for the child to finish and return its reply. Default false."),
                    ]),
                ]),
                "required": .array([.string("prompt")]),
            ])
        ),
        .init(
            server: "grizzyclaw",
            name: "inspect",
            description:
                "Read live GrizzyClaw state (no secrets). action=status (snapshot + suggestions), "
                + "list (scope: workspaces|providers|mcp|scheduled_tasks|skills|models|orchestrator), "
                + "or describe (scope + id). Use this instead of guessing what is configured.",
            inputSchema: .object([
                "type": .string("object"),
                "properties": .object([
                    "action": .object([
                        "type": .string("string"),
                        "enum": .array([.string("status"), .string("list"), .string("describe")]),
                    ]),
                    "scope": .object(["type": .string("string")]),
                    "id": .object(["type": .string("string")]),
                    "name": .object(["type": .string("string")]),
                    "filter": .object(["type": .string("string")]),
                ]),
                "required": .array([.string("action")]),
            ])
        ),
        .init(
            server: "grizzyclaw",
            name: "help",
            description:
                "Read bundled GrizzyClaw guide topics. action=topics lists them; action=read needs topic id "
                + "(orchestrator, chat, workspaces, delegation, scheduler, mcp, skills, settings, memory, security, swarm). "
                + "Always call this before answering questions about GrizzyClaw itself.",
            inputSchema: .object([
                "type": .string("object"),
                "properties": .object([
                    "action": .object([
                        "type": .string("string"),
                        "enum": .array([.string("topics"), .string("read")]),
                    ]),
                    "topic": .object(["type": .string("string")]),
                ]),
                "required": .array([.string("action")]),
            ])
        ),
        .init(
            server: "grizzyclaw",
            name: "config",
            description:
                "Declarative GrizzyClaw settings. action=schema (allowed keys + YAML shape), export (current non-secret snapshot), "
                + "plan (dry run), apply (write after user approval). Secrets are rejected. Nested orchestrator: writes identity.",
            inputSchema: .object([
                "type": .string("object"),
                "properties": .object([
                    "action": .object([
                        "type": .string("string"),
                        "enum": .array([
                            .string("schema"), .string("export"), .string("plan"), .string("apply"),
                        ]),
                    ]),
                    "yaml": .object([
                        "type": .string("string"),
                        "description": .string("YAML document of allow-listed keys for plan/apply."),
                    ]),
                    "sections": .object([
                        "type": .string("array"),
                        "items": .object(["type": .string("string")]),
                    ]),
                ]),
                "required": .array([.string("action")]),
            ])
        ),
        .init(
            server: "grizzyclaw",
            name: "read_file",
            description:
                "Read file content within Allowed Directories. Supports optional line offset and limit.",
            inputSchema: .object([
                "type": .string("object"),
                "properties": .object([
                    "path": .object([
                        "type": .string("string"),
                        "description": .string("Full or relative path to the file inside Allowed Directories."),
                    ]),
                    "offset": .object([
                        "type": .string("integer"),
                        "description": .string("Optional 1-indexed line number to start reading from."),
                    ]),
                    "limit": .object([
                        "type": .string("integer"),
                        "description": .string("Optional maximum number of lines to read."),
                    ]),
                ]),
                "required": .array([.string("path")]),
            ])
        ),
        .init(
            server: "grizzyclaw",
            name: "write_file",
            description:
                "Write or overwrite a file within Allowed Directories. Creates parent directories automatically.",
            inputSchema: .object([
                "type": .string("object"),
                "properties": .object([
                    "path": .object([
                        "type": .string("string"),
                        "description": .string("Full or relative path to the destination file inside Allowed Directories."),
                    ]),
                    "content": .object([
                        "type": .string("string"),
                        "description": .string("File text content to write."),
                    ]),
                ]),
                "required": .array([.string("path"), .string("content")]),
            ])
        ),
        .init(
            server: "grizzyclaw",
            name: "edit_file",
            description:
                "Perform exact string replacement in a file within Allowed Directories.",
            inputSchema: .object([
                "type": .string("object"),
                "properties": .object([
                    "path": .object([
                        "type": .string("string"),
                        "description": .string("Path to the file to edit inside Allowed Directories."),
                    ]),
                    "old_string": .object([
                        "type": .string("string"),
                        "description": .string("Exact text string to find and replace."),
                    ]),
                    "new_string": .object([
                        "type": .string("string"),
                        "description": .string("Replacement text string."),
                    ]),
                    "replace_all": .object([
                        "type": .string("boolean"),
                        "description": .string("When true, replace all occurrences. Default is false (requires unique match)."),
                    ]),
                ]),
                "required": .array([.string("path"), .string("old_string"), .string("new_string")]),
            ])
        ),
        .init(
            server: "grizzyclaw",
            name: "list_directory",
            description:
                "List contents of a folder within Allowed Directories with sizes, types, and modification dates.",
            inputSchema: .object([
                "type": .string("object"),
                "properties": .object([
                    "path": .object([
                        "type": .string("string"),
                        "description": .string("Path to the directory inside Allowed Directories (optional; defaults to first allowed directory)."),
                    ]),
                    "recursive": .object([
                        "type": .string("boolean"),
                        "description": .string("When true, lists subdirectories recursively. Default false."),
                    ]),
                    "limit": .object([
                        "type": .string("integer"),
                        "description": .string("Maximum items to return (default 100)."),
                    ]),
                ]),
            ])
        ),
        .init(
            server: "grizzyclaw",
            name: "list_allowed_directories",
            description:
                "List all directories that agents are permitted to read from and write to.",
            inputSchema: .object([
                "type": .string("object"),
                "properties": .object([:]),
            ])
        ),
        .init(
            server: "grizzyclaw",
            name: "create_directory",
            description:
                "Create a directory (and any intermediate parent directories) within Allowed Directories.",
            inputSchema: .object([
                "type": .string("object"),
                "properties": .object([
                    "path": .object([
                        "type": .string("string"),
                        "description": .string("Path of directory to create inside Allowed Directories."),
                    ]),
                ]),
                "required": .array([.string("path")]),
            ])
        ),
        .init(
            server: "grizzyclaw",
            name: "delete_file",
            description:
                "Delete a file or directory within Allowed Directories.",
            inputSchema: .object([
                "type": .string("object"),
                "properties": .object([
                    "path": .object([
                        "type": .string("string"),
                        "description": .string("Path of the file or directory to delete inside Allowed Directories."),
                    ]),
                ]),
                "required": .array([.string("path")]),
            ])
        ),
    ]
}
