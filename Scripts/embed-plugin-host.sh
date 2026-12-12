#!/usr/bin/env bash
# Copy GrizzyClawCLI into Contents/Helpers inside the .app (sandboxed plugin host).
# Never fail the Xcode app build: a missing CLI only disables .dylib plugins.
set +e
set -u

ROOT="${SRCROOT:-$(cd "$(dirname "$0")/.." && pwd)}"
if [[ -z "${TARGET_BUILD_DIR:-}" ]]; then
  echo "embed-plugin-host: TARGET_BUILD_DIR unset; skipping (not an Xcode app build)."
  exit 0
fi

DEST_DIR="${TARGET_BUILD_DIR}/${CONTENTS_FOLDER_PATH:-Contents}/Helpers"
mkdir -p "$DEST_DIR" || {
  echo "embed-plugin-host: could not create $DEST_DIR; skipping." >&2
  exit 0
}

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
  if [[ -n "$path" && -x "$path" ]]; then
    CLI="$path"
    break
  fi
done

if [[ -z "$CLI" ]]; then
  echo "embed-plugin-host: GrizzyClawCLI not found; skipping (app still runs; .dylib plugins disabled)."
  exit 0
fi

cp -f "$CLI" "$DEST_DIR/GrizzyClawCLI" && chmod +x "$DEST_DIR/GrizzyClawCLI"
if [[ -x "$DEST_DIR/GrizzyClawCLI" ]]; then
  echo "embed-plugin-host: installed $DEST_DIR/GrizzyClawCLI"
else
  echo "embed-plugin-host: copy failed; skipping." >&2
fi
exit 0
