#!/usr/bin/env bash
# Developer ID sign + notarytool. Requires APPLE_ID, APP_SPECIFIC_PASSWORD, TEAM_ID, SIGN_IDENTITY.
set -euo pipefail

APP="${1:?Usage: sign-notarize.sh /path/to/GrizzyClawMac.app}"
IDENTITY="${SIGN_IDENTITY:-Developer ID Application}"
TEAM_ID="${TEAM_ID:-5XKHL47YG3}"
ENTITLEMENTS="${ENTITLEMENTS_FILE:-$(cd "$(dirname "$0")/.." && pwd)/GrizzyClawMac.entitlements}"

codesign --force --deep --options runtime \
  --entitlements "$ENTITLEMENTS" \
  --sign "$IDENTITY" \
  "$APP"

if [[ -n "${APPLE_ID:-}" && -n "${APP_SPECIFIC_PASSWORD:-}" && -n "${TEAM_ID:-}" ]]; then
  ditto -c -k --keepParent "$APP" /tmp/GrizzyClawMac-notarize.zip
  xcrun notarytool submit /tmp/GrizzyClawMac-notarize.zip \
    --apple-id "$APPLE_ID" \
    --password "$APP_SPECIFIC_PASSWORD" \
    --team-id "$TEAM_ID" \
    --wait
  xcrun stapler staple "$APP"
  echo "Notarized and stapled $APP"
else
  echo "Signed $APP (set APPLE_ID / APP_SPECIFIC_PASSWORD / TEAM_ID to notarize)."
fi
