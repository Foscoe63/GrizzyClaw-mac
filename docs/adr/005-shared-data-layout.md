# ADR 005: Shared `~/.grizzyclaw/` data layout with Python app

## Status
Accepted

## Context
The Swift macOS app replaces the Python desktop app but must not orphan existing user data. Users may have years of sessions, workspaces, and memory in `~/.grizzyclaw/`.

## Decision
Keep the exact on-disk formats from the Python app:
- `config.yaml` — merged on load
- `workspaces.json` — same schema
- `sessions/{workspaceId}_gui_user.json` — same naming
- `memory_items` SQLite table — same schema
- `watchers/`, `scheduled_tasks.json`, `triggers.json` — same JSON shapes

## Consequences
- Swift app can read Python-generated data without migration
- Both apps can overwrite each other's changes; coexistence doc warns about concurrent writes
- Enables gradual migration: users can switch back to Python at any time
