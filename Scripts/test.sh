#!/usr/bin/env bash
# Run SwiftPM tests without colliding with Xcode's use of .build/out (codesign .cstemp races).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

BUILD_PATH="${SWIFT_TEST_BUILD_PATH:-.build/swift-test}"

# Remove orphaned codesign temps left by interrupted parallel builds.
find "$ROOT/.build" -name '*.cstemp' -delete 2>/dev/null || true

run_tests() {
  swift test --build-path "$BUILD_PATH" "$@"
}

if run_tests "$@"; then
  exit 0
fi

echo "swift test failed; cleaning test bundles in ${BUILD_PATH} and retrying once..." >&2
find "$BUILD_PATH" -name '*.xctest' -type d -exec rm -rf {} + 2>/dev/null || true
find "$ROOT/.build" -name '*.cstemp' -delete 2>/dev/null || true
run_tests "$@"
