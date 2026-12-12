# ADR 001: SwiftUI shell with two entry points

## Status
Accepted

## Context
The macOS app needs both a SwiftPM executable (`swift run GrizzyClaw`) and an Xcode `.app` target for distribution, debugging, and App Store-style packaging.

## Decision
Use two `@main` entry files that both mount the same `GrizzyClawRootScene`:
- `Sources/RunGrizzy/RunGrizzyEntry.swift` for SPM
- `App/MacHost/GrizzyClawMacApp.swift` for Xcode

Shared UI lives in the `GrizzyClawUI` Swift package. The Xcode app target links this package as a local package reference.

## Consequences
- Single source of truth for UI in `GrizzyClawUI`
- Two thin `@main` files to maintain
- `App/MacHost/GrizzyClawMacApp.swift` must not be named `main.swift` (Swift driver rejects `@main` there)
