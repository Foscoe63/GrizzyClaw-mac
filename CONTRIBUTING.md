# Contributing to GrizzyClaw-mac

## Prerequisites

- macOS 14+
- Xcode 15+ (for app target) or Swift 6.1 toolchain (for SPM)
- `swift` CLI available in PATH

## Build

```bash
# SPM build
swift build

# Run the SwiftUI app
swift run GrizzyClaw

# Run tests (avoids codesign issues with parallel builds)
./Scripts/test.sh
```

## Xcode

1. Open `GrizzyClawMac.xcodeproj`
2. Select scheme `GrizzyClawMac`
3. Run (⌘R)

For detailed troubleshooting, see [docs/xcode-app-target.md](docs/xcode-app-target.md).

## Code style

- Swift formatting is enforced via `.vscode/.swift-format` and Sweetpad.
- Run `swift format --in-place --configuration .vscode/.swift-format Sources/ Tests/` before committing.

## Tests

- Core tests: `swift test --build-path .build/swift-test --filter GrizzyClawCoreTests`
- Agent tests: `swift test --build-path .build/swift-test --filter GrizzyClawAgentTests`
- UI tests: `swift test --build-path .build/swift-test --filter GrizzyClawUITests`

## Before submitting a PR

- [ ] `swift build` succeeds
- [ ] `./Scripts/test.sh` passes
- [ ] No committed `.pyc`, `.build/`, `DerivedData/`, or machine-specific paths
- [ ] `docs/parity-checklist.md` updated if behavior changed
