# Strict concurrency tightening plan

## Current state
All targets use `.unsafeFlags(["-strict-concurrency=minimal"])` in Package.swift. This silences Swift 6 data-race checking.

## Target state
Incremental migration to `-strict-concurrency=complete` target-by-target.

## Order

### 1. GrizzyClawCore (first)
- Fewest UI dependencies
- Most `@MainActor` and `actor` usage already present
- Expected issues: `@unchecked Sendable` on `LocalSession`, `ContinuationGate`, `WorkTimerPair`, `RouterBox`
- Action: Replace custom `NSLock`-based sendable types with `actor` or `@Sendable` closures where possible

### 2. GrizzyClawAgent (second)
- Depends on Core; benefits from Core being clean first
- Expected issues: `Osaurus*BuiltinToolArguments` uses `[String: Any]` heavily; need `@Sendable` wrappers or typed dictionaries
- Action: Introduce typed argument structs for tool calls

### 3. GrizzyClawWorkspaceUI (third)
- Depends only on Core
- Mostly SwiftUI views, which are already `@MainActor`-bound
- Expected issues: minimal; likely just `@Observable` migration readiness

### 4. GrizzyClawUI (last)
- Most AppKit/SwiftUI interop
- Expected issues: `NSViewRepresentable` coordinators, `NSTextView` delegates, `Task` references in views
- Action: Keep `-strict-concurrency=minimal` until Swift 6.1 runtime issues are resolved, or use `@MainActor` more aggressively

## Rollout
1. Change one target at a time
2. Run `swift build` after each change
3. Fix compiler errors before moving to the next target
4. If a target has too many issues, document them in this file and move on

## Notes
- `-strict-concurrency=targeted` is a possible intermediate step if `complete` is too aggressive
- Do NOT remove `@unchecked Sendable` without verifying the underlying type is actually safe
