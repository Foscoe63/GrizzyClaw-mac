# SQLite wrapper proposal

## Problem
`WorkspaceMemoryDatabase.swift` repeats the same pattern in every method:
```swift
var db: OpaquePointer?
guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let db else { throw ... }
defer { sqlite3_close(db) }
// prepare, bind, step, finalize
```

## Proposal
Add a small `SQLite` struct in `GrizzyClawCore`:

```swift
public struct SQLite: Sendable {
    public let db: OpaquePointer
    public init(path: String, mode: Int32) throws
    public func prepare(_ sql: String) throws -> OpaquePointer
    public func run(_ sql: String, bind: (OpaquePointer) -> Void) throws
    public func close()
}
```

## Benefits
- Centralized error handling
- Easier to add WAL mode, busy timeout, tracing
- Reduces `WorkspaceMemoryDatabase.swift` by ~40%
