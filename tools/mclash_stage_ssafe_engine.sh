#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEST_DIR="$ROOT_DIR/libclash/macos"
DEST_BIN="$DEST_DIR/ssafe-engine"
GUARD_DIR="${MCLASH_AI_EXIT_GUARD_DIR:-$HOME/Developer/ai-exit-guard}"
OVERRIDE_BIN="${MCLASH_SSAFE_ENGINE_BIN:-}"

MODE="auto"
FORCE=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --force)
      FORCE=1
      shift
      ;;
    --universal)
      MODE="universal"
      shift
      ;;
    --arch)
      MODE="${2:-auto}"
      shift 2
      ;;
    *)
      shift
      ;;
  esac
done

mkdir -p "$DEST_DIR"

stage_slices_from_universal() {
  local src="$1"
  cp -f "$src" "$DEST_BIN"
  chmod 755 "$DEST_BIN"
  local archs
  archs="$(/usr/bin/lipo -archs "$src")"
  if [[ "$archs" == *arm64* ]]; then
    if [[ "$archs" == "arm64" ]]; then
      cp -f "$src" "$DEST_DIR/ssafe-engine-arm64"
    else
      /usr/bin/lipo "$src" -extract arm64 -output "$DEST_DIR/ssafe-engine-arm64"
    fi
    chmod 755 "$DEST_DIR/ssafe-engine-arm64"
  fi
  if [[ "$archs" == *x86_64* ]]; then
    if [[ "$archs" == "x86_64" ]]; then
      cp -f "$src" "$DEST_DIR/ssafe-engine-x86_64"
    else
      /usr/bin/lipo "$src" -extract x86_64 -output "$DEST_DIR/ssafe-engine-x86_64"
    fi
    chmod 755 "$DEST_DIR/ssafe-engine-x86_64"
  fi
}

if [[ -n "$OVERRIDE_BIN" && -x "$OVERRIDE_BIN" ]]; then
  stage_slices_from_universal "$OVERRIDE_BIN"
  exit 0
fi

if [[ -d "$GUARD_DIR" && -f "$GUARD_DIR/Package.swift" ]]; then
  if [[ "$MODE" == "universal" || "$MODE" == "x86_64" || "$MODE" == "x64" || "$MODE" == "amd64" ]]; then
    UNI_BIN="$GUARD_DIR/.build/apple/Products/Release/ssafe-engine"
    NEEDS_BUILD="$FORCE"
    if [[ ! -x "$UNI_BIN" ]]; then
      NEEDS_BUILD=1
    else
      UNI_ARCHS="$(/usr/bin/lipo -archs "$UNI_BIN" 2>/dev/null || true)"
      if [[ "$UNI_ARCHS" != *arm64* || "$UNI_ARCHS" != *x86_64* ]]; then
        NEEDS_BUILD=1
      elif [[ -n "$(find "$GUARD_DIR/Sources" -name '*.swift' -newer "$UNI_BIN" -print -quit 2>/dev/null)" ]]; then
        NEEDS_BUILD=1
      fi
    fi
    if [[ "$NEEDS_BUILD" -eq 1 ]]; then
      (cd "$GUARD_DIR" && swift build -c release --arch arm64 --arch x86_64 --product ssafe-engine)
    fi
    if [[ -x "$UNI_BIN" ]]; then
      stage_slices_from_universal "$UNI_BIN"
      if [[ "$MODE" == "x86_64" || "$MODE" == "x64" || "$MODE" == "amd64" ]]; then
        cp -f "$DEST_DIR/ssafe-engine-x86_64" "$DEST_BIN"
      fi
      exit 0
    fi
  else
    REL_BIN="$GUARD_DIR/.build/release/ssafe-engine"
    NEEDS_BUILD="$FORCE"
    if [[ ! -x "$REL_BIN" ]]; then
      NEEDS_BUILD=1
    elif [[ -n "$(find "$GUARD_DIR/Sources" -name '*.swift' -newer "$REL_BIN" -print -quit 2>/dev/null)" ]]; then
      NEEDS_BUILD=1
    fi
    if [[ "$NEEDS_BUILD" -eq 1 ]]; then
      (cd "$GUARD_DIR" && swift build -c release --product ssafe-engine)
    fi
    if [[ -x "$REL_BIN" ]]; then
      stage_slices_from_universal "$REL_BIN"
      exit 0
    fi
  fi
fi

if [[ -x "$DEST_BIN" ]]; then
  exit 0
fi

echo "Warning: ssafe-engine source/binary not found; host sidecar will not be bundled." >&2
