# ADR 002: Raw SQLite C API for workspace memory

## Status
Accepted

## Context
Workspace memory must be readable by both the Swift macOS app and the legacy Python app. The Python app uses `sqlite3` directly via `SQLiteMemoryStore`.

## Decision
Use the raw `sqlite3` C API in `WorkspaceMemoryDatabase.swift` rather than a Swift ORM. This guarantees binary compatibility with the Python app's `memory_items` table schema and avoids a heavy dependency.

## Consequences
- No ORM layer; manual statement binding and error handling
- `sqlite3` is linked directly in `GrizzyClawCore`
- Future schema changes must be coordinated with the Python app
- Consider `SQLite.swift` if the project later drops Python parity
