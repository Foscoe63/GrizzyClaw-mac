# ADR 004: Native MCP client with Python fallback

## Status
Accepted

## Context
The app needs to call external MCP tools. The Python app uses a Python helper script (`mcp_call_tool.py`) with stdio/HTTP. A native Swift client using `modelcontextprotocol/swift-sdk` is faster and avoids Python process overhead.

## Decision
Use `GrizzyMCPNativeRuntime` as the primary MCP client. Fall back to the Python helper only when `GRIZZYCLAW_MCP_USE_PYTHON=1` is set or the native client fails to connect.

## Consequences
- Two code paths to maintain (`GrizzyMCPNativeRuntime` + `mcp_call_tool.py`)
- `mcp_call_tool.py` and `mcp_discover.py` are bundled as SPM resources
- Native client handles HTTP + stdio; Python fallback handles edge cases
