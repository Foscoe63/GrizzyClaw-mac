#!/usr/bin/env bash
# App Store thinning: arm64-only slice, strip symbols, drop unused localizations.
set -euo pipefail

APP="${1:?Usage: appstore-thin.sh /path/to/GrizzyClawMac.app}"
if [[ ! -d "$APP" ]]; then
  echo "Not an .app: $APP" >&2
  exit 1
fi

BIN="$APP/Contents/MacOS/GrizzyClawMac"
if [[ -x "$BIN" ]]; then
  ARCHS=$(lipo -archs "$BIN" 2>/dev/null || true)
  if [[ "$ARCHS" == *"x86_64"* && "$ARCHS" == *"arm64"* ]]; then
    lipo -remove x86_64 "$BIN" -output "$BIN.arm64"
    mv "$BIN.arm64" "$BIN"
    chmod +x "$BIN"
  fi
  strip -u -r "$BIN" || true
fi

find "$APP/Contents" -name '*.dylib' -o -name '*.so' | while read -r lib; do
  strip -x "$lib" 2>/dev/null || true
done

# Drop empty lproj leftovers after thinning.
find "$APP/Contents/Resources" -name '*.lproj' -type d -empty -delete 2>/dev/null || true

echo "Thinned $APP"
du -sh "$APP"
