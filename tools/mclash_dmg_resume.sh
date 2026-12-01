#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_DIR="$ROOT_DIR/dist/macos-release"
NOTARY_PROFILE="${MCLASH_NOTARY_PROFILE:-mclash-notary}"
DMG_PATH="${MCLASH_DMG_PATH:-$OUT_DIR/Mclash-0.8.93-2026052901-macos.dmg}"
REPORT_PATH="$OUT_DIR/notary-final-report.md"
COMPLETE_MARKER="$OUT_DIR/notary-complete.marker"

usage() {
  cat <<'USAGE'
Usage:
  tools/mclash_dmg_resume.sh DMG_SUBMISSION_ID

Environment:
  MCLASH_NOTARY_PROFILE   Optional notarytool keychain profile.
  MCLASH_DMG_PATH         Optional DMG path.

Use this when a direct DMG notarization submission is Accepted. It staples the
DMG, validates it, runs spctl, and writes the final release report.
USAGE
}

if [[ $# -ne 1 || "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
  usage
  exit 64
fi

DMG_SUBMISSION_ID="$1"

cd "$ROOT_DIR"

status="$(xcrun notarytool info "$DMG_SUBMISSION_ID" --keychain-profile "$NOTARY_PROFILE" \
  | awk -F ': ' '/status:/ { print $2; exit }')"
if [[ "$status" != "Accepted" ]]; then
  echo "DMG submission $DMG_SUBMISSION_ID is $status, not Accepted yet." >&2
  exit 75
fi

echo "Stapling DMG ticket..."
xcrun stapler staple "$DMG_PATH"
xcrun stapler validate "$DMG_PATH"
spctl -a -vv --type open "$DMG_PATH"

completed_at="$(date '+%Y-%m-%d %H:%M:%S %Z')"
zip_path="$OUT_DIR/Mclash-0.8.93-2026052901-macos.zip"

{
  echo "# Mclash macOS 发布收口报告"
  echo
  echo "- 完成时间：$completed_at"
  echo "- DMG 公证提交 ID：$DMG_SUBMISSION_ID"
  echo "- Notary Profile：$NOTARY_PROFILE"
  echo "- ZIP 路径：$zip_path"
  echo "- DMG 路径：$DMG_PATH"
  echo
  echo "## SHA256"
  echo
  shasum -a 256 "$zip_path" "$DMG_PATH"
  echo
  echo "## 验证摘要"
  echo
  echo '```text'
  xcrun stapler validate "$DMG_PATH" 2>&1
  spctl -a -vv --type open "$DMG_PATH" 2>&1
  echo '```'
} > "$REPORT_PATH"

{
  echo "completedAt=$completed_at"
  echo "dmgSubmissionId=$DMG_SUBMISSION_ID"
  echo "dmgPath=$DMG_PATH"
  echo "reportPath=$REPORT_PATH"
} > "$COMPLETE_MARKER"

echo "Release artifact:"
echo "  $DMG_PATH"
echo "Release report:"
echo "  $REPORT_PATH"
