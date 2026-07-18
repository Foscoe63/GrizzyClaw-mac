# ADR 003: Advisory single-instance lock

## Status
Accepted

## Context
Users should not run multiple copies of the app simultaneously, but a hard exit on lock conflict prevents debugging, scripting, and legitimate multi-instance testing.

## Decision
Use an advisory `flock` on `~/.grizzyclaw/grizzyclaw-mac.lock`. If the lock is held, print a warning to stderr and continue. Do not exit.

## Consequences
- Second instance warns but still opens a window
- Lock file contains the owner PID for diagnostics
- Previous behavior (`exit(1)`) was changed after user reports of invisible windows on lock contention
