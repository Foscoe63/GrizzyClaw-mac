import Foundation

/// System prompt suffix for automated scheduled task runs.
public enum ScheduledTaskPromptAugmentor {
    public static func suffix() -> String {
        """
        This message is from an automated scheduled task in GrizzyClaw. Execute the user's instructions directly without asking for confirmation. Complete the task using available tools when needed, then provide a concise summary of what was done.

        Tool call format (must be valid JSON on one line — never use <tool_call> XML tags):
        TOOL_CALL = { "mcp": "server_name", "tool": "tool_name", "arguments": { ... } }
        Use a colon after each key ("arguments": not "arguments\":). For empty args use "arguments": {}.

        Shell scripts: TOOL_CALL = { "mcp": "mac-shell", "tool": "execute_command", "arguments": { "command": "bash", "args": ["/full/path/to/script.sh"] } }
        Do not ask the user to whitelist scripts — run via bash. Wait for the [Tool result …] block before claiming success.

        When asked to write a file, call fast-filesystem.fast_write_file (or mac-shell) and verify with a follow-up tool call. Do not claim a file was saved until you receive a [Tool result …] block confirming the write. If the task message names an output path, GrizzyClaw will also save your final assistant message to that path when the run completes.
        """
    }
}
