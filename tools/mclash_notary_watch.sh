#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
NOTARY_PROFILE="${MCLASH_NOTARY_PROFILE:-mclash-notary}"
INTERVAL_SECONDS="${MCLASH_NOTARY_INTERVAL_SECONDS:-600}"
MAX_CHECKS="${MCLASH_NOTARY_MAX_CHECKS:-144}"
RUN_RESUME=0

usage() {
  cat <<'USAGE'
Usage:
  tools/mclash_notary_watch.sh SUBMISSION_ID [--resume]

Environment:
  MCLASH_NOTARY_PROFILE          notarytool keychain profile. Default: mclash-notary.
  MCLASH_NOTARY_INTERVAL_SECONDS Poll interval. Default: 600.
  MCLASH_NOTARY_MAX_CHECKS       Max polls before giving up. Default: 144.

Polls Apple notarization status. With --resume, an Accepted app submission
continues with tools/mclash_notary_resume.sh to staple the app and finish DMG
notarization.
USAGE
}

if [[ $# -lt 1 || "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
  usage
  exit 64
fi

SUBMISSION_ID="$1"
shift

while [[ $# -gt 0 ]]; do
  case "$1" in
    --resume)
      RUN_RESUME=1
      shift
      ;;
    *)
      echo "Unknown argument: $1" >&2
      usage >&2
      exit 64
      ;;
  esac
done

cd "$ROOT_DIR"

for ((check = 1; check <= MAX_CHECKS; check++)); do
  timestamp="$(date '+%Y-%m-%d %H:%M:%S %Z')"
  info="$(xcrun notarytool info "$SUBMISSION_ID" --keychain-profile "$NOTARY_PROFILE")"
  status="$(printf '%s\n' "$info" | awk -F ': ' '/status:/ { print $2; exit }')"
  echo "[$timestamp] check $check/$MAX_CHECKS: $SUBMISSION_ID => ${status:-Unknown}"

  case "$status" in
    Accepted)
      echo "$info"
      if [[ "$RUN_RESUME" == "1" ]]; then
        MCLASH_NOTARY_PROFILE="$NOTARY_PROFILE" tools/mclash_notary_resume.sh "$SUBMISSION_ID"
      fi
      exit 0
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

  sleep "$INTERVAL_SECONDS"
done

echo "Timed out waiting for $SUBMISSION_ID after $MAX_CHECKS checks." >&2
exit 75
