#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
STAGED_APP="${1:-$ROOT_DIR/dist/macos-release/stage-arm64/Mclash.app}"
DEST_APP="${2:-/Applications/Mclash.app}"

APP_REQUIREMENT='=anchor apple generic and identifier "com.follow.mclash" and certificate leaf[subject.OU] = "42M7GZT4B7" and certificate leaf[field.1.2.840.113635.100.6.1.13] exists'

if [[ ! -d "$STAGED_APP" ]]; then
  echo "[INSTALL-GUARD] Staged app bundle does not exist: $STAGED_APP" >&2
  exit 64
fi

if [[ ! -f "$STAGED_APP/Contents/Resources/mclash-build.json" ]]; then
  echo "[INSTALL-GUARD] Refusing to install unsealed app missing mclash-build.json: $STAGED_APP" >&2
  exit 65
fi

echo "[INSTALL-GUARD] 1/4 Verifying inner FlClashCore helper signature policy..."
dart "$ROOT_DIR/tools/mclash_helper_policy_smoke.dart" "$STAGED_APP/Contents/MacOS/FlClashCore"

echo "[INSTALL-GUARD] 2/4 Verifying strict deep signature & designated requirement on staged app..."
/usr/bin/codesign --verify --deep --strict --verbose=2 "$STAGED_APP"
/usr/bin/codesign --verify --strict -R "$APP_REQUIREMENT" "$STAGED_APP"

DEST_DIR="$(dirname "$DEST_APP")"
TMP_DEST="$DEST_DIR/.Mclash.app.staging.$$"
trap '/bin/rm -rf "$TMP_DEST"' EXIT

echo "[INSTALL-GUARD] 3/4 Copying into atomic staging bundle ($TMP_DEST) & re-verifying seal..."
/bin/rm -rf "$TMP_DEST"
/usr/bin/ditto "$STAGED_APP" "$TMP_DEST"
/usr/bin/xattr -cr "$TMP_DEST"
/usr/bin/codesign --verify --deep --strict --verbose=2 "$TMP_DEST"
/usr/bin/codesign --verify --strict -R "$APP_REQUIREMENT" "$TMP_DEST"

echo "[INSTALL-GUARD] 4/4 Stopping any running Mclash instance (without touching external apps) & swapping atomically..."
/usr/bin/osascript -e 'tell application id "com.follow.mclash" to quit' >/dev/null 2>&1 || true
for _ in 1 2 3 4 5 6; do
  if ! /usr/bin/pgrep -f "$DEST_APP/Contents/MacOS/mclash" >/dev/null 2>&1; then
    break
  fi
  sleep 0.3
done
/usr/bin/pkill -TERM -f "$DEST_APP/Contents/MacOS/mclash" >/dev/null 2>&1 || true
/usr/bin/pkill -TERM -f "$DEST_APP/Contents/MacOS/FlClashCore" >/dev/null 2>&1 || true

/bin/rm -rf "$DEST_APP"
/bin/mv "$TMP_DEST" "$DEST_APP"

/usr/bin/codesign --verify --deep --strict --verbose=2 "$DEST_APP"
echo "[INSTALL-GUARD] Installed & strictly verified: $DEST_APP"
