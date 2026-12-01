#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SUBMISSION_ID="${MCLASH_APP_SUBMISSION_ID:-2d3e7401-9b7b-4509-9b68-a024667ced67}"
DMG_SUBMISSION_ID="${MCLASH_DMG_SUBMISSION_ID:-473b73c7-b51e-4103-b681-2f600382cd5c}"
NOTARY_PROFILE="${MCLASH_NOTARY_PROFILE:-skyapp}"
COMPLETE_MARKER="$ROOT_DIR/dist/macos-release/notary-complete.marker"

cd "$ROOT_DIR"

mkdir -p "$ROOT_DIR/dist/macos-release"

if [[ -f "$COMPLETE_MARKER" ]]; then
  echo "Already complete: $(cat "$COMPLETE_MARKER")"
  exit 0
fi

timestamp="$(date '+%Y-%m-%d %H:%M:%S %Z')"

if [[ -n "$DMG_SUBMISSION_ID" ]]; then
  dmg_info="$(xcrun notarytool info "$DMG_SUBMISSION_ID" --keychain-profile "$NOTARY_PROFILE")"
  dmg_status="$(printf '%s\n' "$dmg_info" | awk -F ': ' '/status:/ { print $2; exit }')"
  echo "[$timestamp] DMG $DMG_SUBMISSION_ID => ${dmg_status:-Unknown}"
  case "$dmg_status" in
    Accepted)
      echo "$dmg_info"
      MCLASH_NOTARY_PROFILE="$NOTARY_PROFILE" tools/mclash_dmg_resume.sh "$DMG_SUBMISSION_ID"
      exit 0
      ;;
    Invalid|Rejected)
      echo "$dmg_info"
      xcrun notarytool log "$DMG_SUBMISSION_ID" --keychain-profile "$NOTARY_PROFILE" || true
      exit 1
      ;;
  esac
fi

info="$(xcrun notarytool info "$SUBMISSION_ID" --keychain-profile "$NOTARY_PROFILE")"
status="$(printf '%s\n' "$info" | awk -F ': ' '/status:/ { print $2; exit }')"
echo "[$timestamp] APP $SUBMISSION_ID => ${status:-Unknown}"

case "$status" in
  Accepted)
    echo "$info"
    MCLASH_NOTARY_PROFILE="$NOTARY_PROFILE" tools/mclash_notary_resume.sh "$SUBMISSION_ID"
    {
      echo "completedAt=$timestamp"
      echo "submissionId=$SUBMISSION_ID"
    } > "$COMPLETE_MARKER"
    ;;
  Invalid|Rejected)
    echo "$info"
    xcrun notarytool log "$SUBMISSION_ID" --keychain-profile "$NOTARY_PROFILE" || true
    exit 1
    ;;
  "In Progress")
    ;;
  *)
    echo "$info"
    ;;
esac
