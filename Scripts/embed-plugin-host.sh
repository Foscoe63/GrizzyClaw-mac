#!/usr/bin/env bash
# Copy GrizzyClawCLI into Contents/Helpers inside the .app (sandboxed plugin host).
set -euo pipefail

ROOT="${SRCROOT:-$(cd "$(dirname "$0")/.." && pwd)}"
DEST_DIR="${TARGET_BUILD_DIR:-}/$(CONTENTS_FOLDER_PATH:-Contents)/Helpers"
if [[ -z "${TARGET_BUILD_DIR:-}" ]]; then
  echo "embed-plugin-host: TARGET_BUILD_DIR unset; skipping (not an Xcode app build)."
  exit 0
fi

mkdir -p "$DEST_DIR"
candidates=(
  "${BUILT_PRODUCTS_DIR:-}/GrizzyClawCLI"
  "${BUILD_DIR:-}/Release/GrizzyClawCLI"
  "${BUILD_DIR:-}/Debug/GrizzyClawCLI"
  "$ROOT/.build/release/GrizzyClawCLI"
  "$ROOT/.build/debug/GrizzyClawCLI"
  "$ROOT/Build/Products/Release/GrizzyClawCLI"
  "$ROOT/Build/Products/Debug/GrizzyClawCLI"
)

CLI=""
for path in "${candidates[@]}"; do
  if [[ -x "$path" ]]; then
    CLI="$path"
    break
  fi
done

if [[ -z "$CLI" ]]; then
  echo "embed-plugin-host: building GrizzyClawCLI via SwiftPM…"
  (cd "$ROOT" && swift build --product GrizzyClawCLI -c release)
  CLI="$ROOT/.build/release/GrizzyClawCLI"
fi

if [[ ! -x "$CLI" ]]; then
  echo "embed-plugin-host: GrizzyClawCLI not found; plugin .dylib host will be missing." >&2
  exit 0
fi

cp -f "$CLI" "$DEST_DIR/GrizzyClawCLI"
chmod +x "$DEST_DIR/GrizzyClawCLI"
echo "embed-plugin-host: installed $DEST_DIR/GrizzyClawCLI"
