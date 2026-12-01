#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
NOTARY_PROFILE="${MCLASH_NOTARY_PROFILE:-skyapp}"
APP_SUBMISSION_ID="${MCLASH_APP_SUBMISSION_ID:-2d3e7401-9b7b-4509-9b68-a024667ced67}"
DMG_SUBMISSION_ID="${MCLASH_DMG_SUBMISSION_ID:-473b73c7-b51e-4103-b681-2f600382cd5c}"
PROBE_SUBMISSION_ID="${MCLASH_PROBE_SUBMISSION_ID:-aa5b3f3e-df60-443e-8283-c4e770ee24b4}"
ESCALATION_EPOCH="${MCLASH_ESCALATION_EPOCH:-1781537040}"
OUT_DIR="$ROOT_DIR/dist/macos-release"
MARKER="$OUT_DIR/apple-notary-escalation-needed.marker"
REPORT="$OUT_DIR/apple-notary-escalation-2026-06-15.md"

status_for() {
  local id="$1"
  xcrun notarytool info "$id" --keychain-profile "$NOTARY_PROFILE" \
    | awk -F ': ' '/status:/ { print $2; exit }'
}

cd "$ROOT_DIR"
mkdir -p "$OUT_DIR"

now_epoch="$(date +%s)"
app_status="$(status_for "$APP_SUBMISSION_ID")"
dmg_status="$(status_for "$DMG_SUBMISSION_ID")"
probe_status="$(status_for "$PROBE_SUBMISSION_ID")"

echo "app=$app_status id=$APP_SUBMISSION_ID"
echo "dmg=$dmg_status id=$DMG_SUBMISSION_ID"
echo "probe=$probe_status id=$PROBE_SUBMISSION_ID"

if [[ "$app_status" == "Accepted" || "$dmg_status" == "Accepted" ]]; then
  rm -f "$MARKER"
  echo "At least one releasable submission is Accepted; escalation is not needed."
  exit 0
fi

if [[ "$app_status" == "Invalid" || "$app_status" == "Rejected" || "$dmg_status" == "Invalid" || "$dmg_status" == "Rejected" ]]; then
  rm -f "$MARKER"
  echo "A releasable submission reached terminal failure; inspect notarytool log before escalating."
  exit 1
fi

if (( now_epoch >= ESCALATION_EPOCH )) \
  && [[ "$app_status" == "In Progress" ]] \
  && [[ "$dmg_status" == "In Progress" ]] \
  && [[ "$probe_status" == "In Progress" ]]; then
  {
    echo "createdAt=$(date '+%Y-%m-%d %H:%M:%S %Z')"
    echo "reason=app_zip_direct_dmg_and_probe_still_in_progress_after_threshold"
    echo "appSubmissionId=$APP_SUBMISSION_ID"
    echo "dmgSubmissionId=$DMG_SUBMISSION_ID"
    echo "probeSubmissionId=$PROBE_SUBMISSION_ID"
    echo "reportPath=$REPORT"
  } > "$MARKER"
  echo "ESCALATE: $MARKER"
  exit 75
fi

rm -f "$MARKER"
echo "Escalation threshold not reached or evidence incomplete."
