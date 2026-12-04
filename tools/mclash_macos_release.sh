#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BASE_APP_PATH="$ROOT_DIR/build/macos/Build/Products/Release/mclash.app"
ENTITLEMENTS="$ROOT_DIR/macos/Runner/Release.entitlements"
OUT_DIR="$ROOT_DIR/dist/macos-release"
NOTARY_PROFILE="${MCLASH_NOTARY_PROFILE:-skyapp}"
NOTARY_TIMEOUT="${MCLASH_NOTARY_TIMEOUT:-30m}"
IDENTITY="${MCLASH_DEVELOPER_ID:-}"
SKIP_NOTARY=0
TARGET_ARCH="${MCLASH_RELEASE_ARCH:-dual}"

usage() {
  cat <<'USAGE'
Usage:
  tools/mclash_macos_release.sh [--arch dual|arm64|x64|universal] [--skip-notary]

Environment:
  MCLASH_DEVELOPER_ID      Optional exact Developer ID Application identity.
  MCLASH_NOTARY_PROFILE    Optional notarytool keychain profile. Default: skyapp.
  MCLASH_NOTARY_TIMEOUT    Optional notarytool wait timeout. Default: 30m.
  MCLASH_RELEASE_ARCH      Default target flavor: dual (arm64 + x64), arm64, x64, or universal.

The script builds Release, verifies Mach-O slices & IPC smoke tests, signs
inside-out with Developer ID (never --deep), notarizes, staples, and creates DMGs.
USAGE
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --skip-notary)
      SKIP_NOTARY=1
      shift
      ;;
    --arch)
      TARGET_ARCH="${2:-}"
      shift 2
      ;;
    --help|-h)
      usage
      exit 0
      ;;
    *)
      echo "Unknown argument: $1" >&2
      usage >&2
      exit 64
      ;;
  esac
done

case "$TARGET_ARCH" in
  dual|arm64|x64|universal) ;;
  amd64|x86_64) TARGET_ARCH="x64" ;;
  *)
    echo "Unsupported --arch '$TARGET_ARCH' (expected: dual, arm64, x64, universal)" >&2
    exit 64
    ;;
esac

find_identity() {
  if [[ -n "$IDENTITY" ]]; then
    echo "$IDENTITY"
    return
  fi
  security find-identity -p codesigning -v \
    | awk -F '"' '/Developer ID Application/ { print $2; exit }'
}

require_identity() {
  IDENTITY="$(find_identity)"
  if [[ -z "$IDENTITY" ]]; then
    echo "No Developer ID Application identity was found in the current keychain." >&2
    exit 65
  fi
  echo "Using signing identity: $IDENTITY"
}

require_notary_profile() {
  if [[ "$SKIP_NOTARY" == "1" ]]; then
    echo "Skipping notarization by request."
    return
  fi
  if ! xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" >/dev/null 2>&1; then
    echo "notarytool profile \"$NOTARY_PROFILE\" is not available or not valid." >&2
    exit 66
  fi
  echo "Using notary profile: $NOTARY_PROFILE"
}

version_name() {
  awk '/^version:/ { print $2; exit }' "$ROOT_DIR/pubspec.yaml" | tr '+' '-'
}

ts_flag() {
  if [[ "$SKIP_NOTARY" == "1" ]]; then
    echo "--timestamp=none"
  else
    echo "--timestamp"
  fi
}

codesign_retry() {
  local attempt
  for attempt in 1 2 3 4; do
    if env -u http_proxy -u https_proxy -u HTTP_PROXY -u HTTPS_PROXY -u all_proxy -u ALL_PROXY codesign "$@"; then
      return 0
    fi
    if [[ "$attempt" -lt 4 ]]; then
      echo "codesign transient failure (attempt $attempt/4), retrying in 2s..." >&2
      sleep 2
    fi
  done
  return 1
}

notary_submit_reliable() {
  local file_path="$1"
  local attempt
  for attempt in $(seq 1 12); do
    local mode=$(( (attempt - 1) % 4 ))
    local use_proxy=0
    local s3_flag="--no-s3-acceleration"
    case "$mode" in
      0) use_proxy=1; s3_flag="--no-s3-acceleration" ;;
      1) use_proxy=0; s3_flag="--no-s3-acceleration" ;;
      2) use_proxy=1; s3_flag="--s3-acceleration" ;;
      3) use_proxy=0; s3_flag="--s3-acceleration" ;;
    esac
    echo "Submitting $(basename "$file_path") to Apple Notary (attempt $attempt/12, proxy=$use_proxy, $s3_flag)..."
    if python3 - "$file_path" "$NOTARY_PROFILE" "$NOTARY_TIMEOUT" "$s3_flag" "$use_proxy" <<'PY'
import os, re, socket, subprocess, sys
path, profile, timeout_str, s3_flag, use_proxy = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4], int(sys.argv[5])
m = re.match(r"^(\d+)([smh]?)$", timeout_str.strip())
mult = {"s": 1, "m": 60, "h": 3600, "": 1}
py_timeout = (int(m.group(1)) * mult[m.group(2)] + 60) if m else 1860
env = dict(os.environ)
for k in ("http_proxy", "https_proxy", "HTTP_PROXY", "HTTPS_PROXY", "all_proxy", "ALL_PROXY"):
    env.pop(k, None)
if use_proxy == 1:
    try:
        with socket.create_connection(("127.0.0.1", 7890), timeout=0.5):
            for k in ("http_proxy", "https_proxy", "HTTP_PROXY", "HTTPS_PROXY"):
                env[k] = "http://127.0.0.1:7890"
    except OSError:
        pass
try:
    proc = subprocess.run(
        [
            "xcrun", "notarytool", "submit", path,
            "--keychain-profile", profile,
            s3_flag,
            "--wait",
            "--timeout", timeout_str,
        ],
        env=env,
        timeout=py_timeout,
    )
    sys.exit(proc.returncode)
except subprocess.TimeoutExpired:
    sys.exit(124)
PY
    then
      return 0
    fi
    echo "notarytool attempt $attempt failed or timed out; retrying in 5s..." >&2
    sleep 5
  done
  return 1
}

sign_code() {
  local path="$1"
  codesign_retry --force "$(ts_flag)" --options runtime --sign "$IDENTITY" "$path"
}

sign_nested_helper_app() {
  local helper_app="$1"
  if [[ -d "$helper_app/Contents/Frameworks" ]]; then
    while IFS= read -r -d '' dylib; do
      sign_code "$dylib"
    done < <(find "$helper_app/Contents/Frameworks" -type f -name '*.dylib' -print0)
    while IFS= read -r -d '' framework; do
      sign_code "$framework"
    done < <(find "$helper_app/Contents/Frameworks" -type d -name '*.framework' -print0)
  fi
  sign_code "$helper_app"
}

sign_embedded_helper_archives() {
  local app_bundle="$1"
  local bundle_resources="$app_bundle/Contents/Resources/LaunchAtLogin_LaunchAtLogin.bundle/Contents/Resources"
  if [[ ! -d "$bundle_resources" ]]; then
    return
  fi

  local helper_zip
  while IFS= read -r -d '' helper_zip; do
    echo "Signing embedded helper archive: $helper_zip"
    local temp_dir
    temp_dir="$(mktemp -d)"
    ditto -x -k "$helper_zip" "$temp_dir"
    xattr -cr "$temp_dir/LaunchAtLoginHelper.app"
    sign_nested_helper_app "$temp_dir/LaunchAtLoginHelper.app"
    rm -f "$helper_zip"
    (cd "$temp_dir" && COPYFILE_DISABLE=1 ditto -c -k --norsrc --keepParent LaunchAtLoginHelper.app "$helper_zip")
    rm -rf "$temp_dir"
  done < <(find "$bundle_resources" -maxdepth 1 -type f -name 'LaunchAtLoginHelper*.zip' -print0)
}

assert_binary_has_arch() {
  local bin_path="$1"
  local required_arch="$2"
  local archs
  archs="$(/usr/bin/lipo -archs "$bin_path")"
  if [[ " $archs " != *" $required_arch "* ]]; then
    echo "ERROR: $bin_path missing required architecture '$required_arch' (found: $archs)" >&2
    exit 70
  fi
}

assert_binary_exact_archs() {
  local bin_path="$1"
  local expected_archs="$2"
  local archs
  archs="$(/usr/bin/lipo -archs "$bin_path" | xargs)"
  if [[ "$archs" != "$expected_archs" ]]; then
    echo "ERROR: $bin_path architecture mismatch: expected '$expected_archs', found '$archs'" >&2
    exit 70
  fi
}

assert_bundle_architectures() {
  local app_bundle="$1"
  local flavor="$2"
  local expected_archs=""
  case "$flavor" in
    arm64) expected_archs="arm64" ;;
    x64) expected_archs="x86_64" ;;
    universal) expected_archs="x86_64 arm64" ;;
  esac

  check_one() {
    local bin_path="$1"
    if [[ "$flavor" == "universal" ]]; then
      assert_binary_has_arch "$bin_path" "arm64"
      assert_binary_has_arch "$bin_path" "x86_64"
    else
      assert_binary_exact_archs "$bin_path" "$expected_archs"
    fi
  }

  check_one "$app_bundle/Contents/MacOS/mclash"
  check_one "$app_bundle/Contents/MacOS/FlClashCore"
  if [[ -x "$app_bundle/Contents/Helpers/ssafe-engine" ]]; then
    check_one "$app_bundle/Contents/Helpers/ssafe-engine"
  fi
  while IFS= read -r -d '' fw; do
    local fw_name
    fw_name="$(basename "$fw" .framework)"
    if [[ -f "$fw/Versions/A/$fw_name" ]]; then
      check_one "$fw/Versions/A/$fw_name"
    elif [[ -f "$fw/$fw_name" ]]; then
      check_one "$fw/$fw_name"
    fi
  done < <(find "$app_bundle/Contents/Frameworks" -maxdepth 1 -type d -name '*.framework' -print0)
  echo "Verified Mach-O architectures ($flavor): mclash=[$(/usr/bin/lipo -archs "$app_bundle/Contents/MacOS/mclash")] FlClashCore=[$(/usr/bin/lipo -archs "$app_bundle/Contents/MacOS/FlClashCore")]"
}

sign_app_bundle() {
  local app_bundle="$1"
  (
    set -euo pipefail
    xattr -cr "$app_bundle"
    sign_embedded_helper_archives "$app_bundle"

    echo "Signing nested code in $app_bundle..."
    if [[ -d "$app_bundle/Contents/Frameworks" ]]; then
      while IFS= read -r -d '' framework; do
        sign_code "$framework"
      done < <(find "$app_bundle/Contents/Frameworks" -type d -name '*.framework' -print0)
    fi
    while IFS= read -r -d '' bundle; do
      sign_code "$bundle"
    done < <(find "$app_bundle/Contents" -type d -name '*.bundle' -print0)

    if [[ -x "$app_bundle/Contents/MacOS/FlClashCore" ]]; then
      codesign_retry --force "$(ts_flag)" --options runtime \
        --identifier com.follow.mclash.core --sign "$IDENTITY" \
        "$app_bundle/Contents/MacOS/FlClashCore"
      dart tools/mclash_helper_policy_smoke.dart "$app_bundle/Contents/MacOS/FlClashCore"
    fi
    if [[ -x "$app_bundle/Contents/Helpers/ssafe-engine" ]]; then
      codesign_retry --force "$(ts_flag)" --options runtime \
        --identifier com.follow.mclash.host-engine --sign "$IDENTITY" \
        "$app_bundle/Contents/Helpers/ssafe-engine"
    fi
    python3 tools/mclash_build_manifest.py "$app_bundle"

    echo "Signing outer app bundle ($app_bundle)..."
    codesign_retry \
      --force \
      "$(ts_flag)" \
      --options runtime \
      --entitlements "$ENTITLEMENTS" \
      --sign "$IDENTITY" \
      "$app_bundle"

    echo "Verifying app signature ($app_bundle)..."
    codesign --verify --deep --strict --verbose=2 "$app_bundle"
  ) || {
    local rc=$?
    echo "[SIGN-GUARD] Failed to seal/verify $app_bundle (exit=$rc); purging unsealed bundle so it can never be installed." >&2
    rm -rf "$app_bundle"
    return "$rc"
  }
}

notarize_and_package_flavor() {
  local flavor="$1"
  local version="$2"
  local core_src="$3"
  local engine_src="$4"

  local stage_root="$OUT_DIR/stage-$flavor"
  local staged_app="$stage_root/Mclash.app"
  rm -rf "$stage_root"
  mkdir -p "$stage_root"
  case "$flavor" in
    arm64) ditto --arch arm64 "$BASE_APP_PATH" "$staged_app" ;;
    x64) ditto --arch x86_64 "$BASE_APP_PATH" "$staged_app" ;;
    *) ditto "$BASE_APP_PATH" "$staged_app" ;;
  esac

  cp -f "$core_src" "$staged_app/Contents/MacOS/FlClashCore"
  chmod 755 "$staged_app/Contents/MacOS/FlClashCore"
  if [[ -n "$engine_src" && -x "$engine_src" ]]; then
    mkdir -p "$staged_app/Contents/Helpers"
    cp -f "$engine_src" "$staged_app/Contents/Helpers/ssafe-engine"
    chmod 755 "$staged_app/Contents/Helpers/ssafe-engine"
  fi
  if [[ -f "$ROOT_DIR/tools/mclash-agent" ]]; then
    mkdir -p "$staged_app/Contents/Resources/tools"
    cp -f "$ROOT_DIR/tools/mclash-agent" "$staged_app/Contents/Resources/tools/mclash-agent"
    chmod 755 "$staged_app/Contents/Resources/tools/mclash-agent"
  fi

  assert_bundle_architectures "$staged_app" "$flavor"
  sign_app_bundle "$staged_app"

  local dmg_staging="$stage_root/dmg-root"
  local dmg_path="$OUT_DIR/Mclash-$version-macos-$flavor.dmg"
  rm -rf "$dmg_staging" "$dmg_path"
  mkdir -p "$dmg_staging"
  ditto "$staged_app" "$dmg_staging/Mclash.app"
  ln -s /Applications "$dmg_staging/Applications"
  hdiutil create \
    -volname "Mclash" \
    -srcfolder "$dmg_staging" \
    -ov \
    -format ULMO \
    "$dmg_path" >/dev/null
  codesign_retry --force "$(ts_flag)" --sign "$IDENTITY" "$dmg_path"

  if [[ "$SKIP_NOTARY" != "1" ]]; then
    echo "Submitting $flavor DMG (outer container + inner Mclash.app) for notarization..."
    notary_submit_reliable "$dmg_path"
    xcrun stapler staple "$dmg_path"
    xcrun stapler validate "$dmg_path"
    spctl -a -vv --type open --context context:primary-signature "$dmg_path"
    xcrun stapler staple "$staged_app" || true
    spctl -a -vv --type execute "$staged_app"
  fi

  local zip_path="$OUT_DIR/Mclash-$version-macos-$flavor.zip"
  rm -f "$zip_path"
  COPYFILE_DISABLE=1 ditto -c -k --norsrc --keepParent "$staged_app" "$zip_path"

  rm -rf "$dmg_staging"
  echo "Completed $flavor artifact: $dmg_path"
}

run_core_smoke_and_tests() {
  local core_bin="$1"
  local label="$2"
  echo "Running real-core IPC smoke & regression suite ($label: $core_bin)..."
  python3 tools/mclash_core_smoke.py "$core_bin"
  MCLASH_TEST_CORE="$core_bin" \
    MCLASH_TEST_PROVIDER_ONLY=1 \
    flutter test --no-pub \
    test/core/global_mode_real_core_test.dart \
    test/core/ai_shield_real_core_test.dart
}

can_run_x86_64_on_host() {
  if [[ "$(uname -m)" == "x86_64" ]]; then
    return 0
  fi
  /usr/bin/arch -x86_64 /usr/bin/uname -m >/dev/null 2>&1
}

main() {
  cd "$ROOT_DIR"
  require_identity
  require_notary_profile

  echo "Building macOS Release ($TARGET_ARCH)..."
  mkdir -p "$OUT_DIR"
  if [[ "${MCLASH_REUSE_BUILD:-0}" == "1" && -d "$BASE_APP_PATH" && -x "$ROOT_DIR/libclash/macos/FlClashCore-arm64" && -x "$ROOT_DIR/libclash/macos/FlClashCore-amd64" ]]; then
    echo "Reusing already-compiled Release mclash.app and FlClashCore slices..."
  else
    unset PUB_HOSTED_URL
    flutter pub get --offline --enforce-lockfile

    if [[ "$TARGET_ARCH" == "arm64" ]]; then
      bash tools/mclash_stage_ssafe_engine.sh --arch arm64
      bash plugins/setup/buildkit/run_build_tool.sh macos --arch arm64
    elif [[ "$TARGET_ARCH" == "x64" ]]; then
      bash tools/mclash_stage_ssafe_engine.sh --arch x86_64
      bash plugins/setup/buildkit/run_build_tool.sh macos --arch amd64
    else
      bash tools/mclash_stage_ssafe_engine.sh --universal
      bash plugins/setup/buildkit/run_build_tool.sh macos --arch universal
    fi

    RUBYOPT=-rlogger flutter build macos --release --no-pub --dart-define=APP_ENV=stable

    if [[ "$TARGET_ARCH" == "dual" || "$TARGET_ARCH" == "arm64" || "$TARGET_ARCH" == "universal" ]]; then
      run_core_smoke_and_tests "$ROOT_DIR/libclash/macos/FlClashCore-arm64" "arm64"
    fi
    if [[ "$TARGET_ARCH" == "dual" || "$TARGET_ARCH" == "x64" || "$TARGET_ARCH" == "universal" ]]; then
      if can_run_x86_64_on_host; then
        run_core_smoke_and_tests "$ROOT_DIR/libclash/macos/FlClashCore-amd64" "x86_64"
        if [[ -x "$ROOT_DIR/libclash/macos/ssafe-engine-x86_64" ]]; then
          /usr/bin/arch -x86_64 "$ROOT_DIR/libclash/macos/ssafe-engine-x86_64" --help >/dev/null
        fi
      else
        echo "Skipping x86_64 runtime execution check (Rosetta 2 not installed on arm64 host)."
      fi
    fi
  fi

  local version
  version="$(version_name)"

  case "$TARGET_ARCH" in
    arm64)
      notarize_and_package_flavor "arm64" "$version" \
        "$ROOT_DIR/libclash/macos/FlClashCore-arm64" \
        "$ROOT_DIR/libclash/macos/ssafe-engine-arm64"
      cp -f "$OUT_DIR/Mclash-$version-macos-arm64.dmg" "$OUT_DIR/Mclash-$version-macos.dmg"
      ;;
    x64)
      notarize_and_package_flavor "x64" "$version" \
        "$ROOT_DIR/libclash/macos/FlClashCore-amd64" \
        "$ROOT_DIR/libclash/macos/ssafe-engine-x86_64"
      ;;
    universal)
      notarize_and_package_flavor "universal" "$version" \
        "$ROOT_DIR/libclash/macos/FlClashCore" \
        "$ROOT_DIR/libclash/macos/ssafe-engine"
      cp -f "$OUT_DIR/Mclash-$version-macos-universal.dmg" "$OUT_DIR/Mclash-$version-macos.dmg"
      ;;
    dual)
      notarize_and_package_flavor "arm64" "$version" \
        "$ROOT_DIR/libclash/macos/FlClashCore-arm64" \
        "$ROOT_DIR/libclash/macos/ssafe-engine-arm64"
      notarize_and_package_flavor "x64" "$version" \
        "$ROOT_DIR/libclash/macos/FlClashCore-amd64" \
        "$ROOT_DIR/libclash/macos/ssafe-engine-x86_64"
      cp -f "$OUT_DIR/Mclash-$version-macos-arm64.dmg" "$OUT_DIR/Mclash-$version-macos.dmg"
      ;;
  esac

  echo "Release artifacts ready in $OUT_DIR:"
  ls -lh "$OUT_DIR"/Mclash-"$version"-macos*.dmg
}

main
