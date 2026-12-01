#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_PATH="$ROOT_DIR/build/macos/Build/Products/Release/mclash.app"
OUT_DIR="$ROOT_DIR/dist/macos-release"
NOTARY_PROFILE="${MCLASH_NOTARY_PROFILE:-mclash-notary}"
NOTARY_TIMEOUT="${MCLASH_NOTARY_TIMEOUT:-30m}"
IDENTITY="${MCLASH_DEVELOPER_ID:-}"
REPORT_PATH="$OUT_DIR/notary-final-report.md"
COMPLETE_MARKER="$OUT_DIR/notary-complete.marker"

usage() {
  cat <<'USAGE'
Usage:
  tools/mclash_notary_resume.sh APP_SUBMISSION_ID

Environment:
  MCLASH_DEVELOPER_ID      Optional exact Developer ID Application identity.
  MCLASH_NOTARY_PROFILE   Optional notarytool keychain profile. Default: mclash-notary.
  MCLASH_NOTARY_TIMEOUT   Optional notarytool wait timeout for DMG. Default: 30m.

Use this after an app zip submission eventually becomes Accepted. It staples the
app, creates/signs the DMG, notarizes the DMG, staples it, and runs final checks.
USAGE
}

if [[ $# -ne 1 || "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
  usage
  exit 64
fi

APP_SUBMISSION_ID="$1"

find_identity() {
  if [[ -n "$IDENTITY" ]]; then
    echo "$IDENTITY"
    return
  fi
  security find-identity -p codesigning -v \
    | awk -F '"' '/Developer ID Application/ { print $2; exit }'
}

version_name() {
  awk '/^version:/ { print $2; exit }' "$ROOT_DIR/pubspec.yaml" \
    | tr '+' '-'
}

require_accepted() {
  local status
  status="$(xcrun notarytool info "$APP_SUBMISSION_ID" --keychain-profile "$NOTARY_PROFILE" \
    | awk -F ': ' '/status:/ { print $2; exit }')"
  if [[ "$status" != "Accepted" ]]; then
    echo "Submission $APP_SUBMISSION_ID is $status, not Accepted yet." >&2
    exit 75
  fi
}

create_dmg() {
  local version="$1"
  local staging="$OUT_DIR/staging"
  local dmg_path="$OUT_DIR/Mclash-$version-macos.dmg"
  rm -rf "$staging"
  mkdir -p "$staging"
  ditto "$APP_PATH" "$staging/Mclash.app"
  ln -s /Applications "$staging/Applications"
  hdiutil create \
    -volname "Mclash" \
    -srcfolder "$staging" \
    -ov \
    -format UDZO \
    "$dmg_path" >/dev/null
  codesign --force --timestamp --sign "$IDENTITY" "$dmg_path"
  echo "$dmg_path"
}

write_report() {
  local dmg_path="$1"
  local zip_path="$2"
  local completed_at
  completed_at="$(date '+%Y-%m-%d %H:%M:%S %Z')"

  {
    echo "# Mclash macOS 发布收口报告"
    echo
    echo "- 完成时间：$completed_at"
    echo "- App 公证提交 ID：$APP_SUBMISSION_ID"
    echo "- Notary Profile：$NOTARY_PROFILE"
    echo "- 签名身份：$IDENTITY"
    echo "- App 路径：$APP_PATH"
    echo "- ZIP 路径：$zip_path"
    echo "- DMG 路径：$dmg_path"
    echo
    echo "## SHA256"
    echo
    shasum -a 256 "$zip_path" "$dmg_path"
    echo
    echo "## 验证摘要"
    echo
    echo '```text'
    codesign --verify --deep --strict --verbose=2 "$APP_PATH" 2>&1
    xcrun stapler validate "$APP_PATH" 2>&1
    xcrun stapler validate "$dmg_path" 2>&1
    spctl -a -vv --type open "$dmg_path" 2>&1
    echo '```'
  } > "$REPORT_PATH"

  {
    echo "completedAt=$completed_at"
    echo "submissionId=$APP_SUBMISSION_ID"
    echo "dmgPath=$dmg_path"
    echo "reportPath=$REPORT_PATH"
  } > "$COMPLETE_MARKER"
}

cd "$ROOT_DIR"
IDENTITY="$(find_identity)"
if [[ -z "$IDENTITY" ]]; then
  echo "No Developer ID Application identity was found." >&2
  exit 65
fi

require_accepted

echo "Stapling app ticket..."
xcrun stapler staple "$APP_PATH"
xcrun stapler validate "$APP_PATH"

version="$(version_name)"
zip_path="$OUT_DIR/Mclash-$version-macos.zip"
dmg_path="$(create_dmg "$version")"

echo "Submitting DMG for notarization..."
xcrun notarytool submit "$dmg_path" --keychain-profile "$NOTARY_PROFILE" --wait --timeout "$NOTARY_TIMEOUT"
xcrun stapler staple "$dmg_path"
xcrun stapler validate "$dmg_path"
spctl -a -vv --type open "$dmg_path"
write_report "$dmg_path" "$zip_path"

echo "Release artifact:"
echo "  $dmg_path"
echo "Release report:"
echo "  $REPORT_PATH"
