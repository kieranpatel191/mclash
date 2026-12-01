#!/usr/bin/env bash
set -euo pipefail
export PATH="/Users/fengyang-macbook-m2max/development/flutter/bin:/Users/fengyang-macbook-m2max/.local/node-v22.22.0-darwin-arm64/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin:$PATH"
cd "$(dirname "$0")/.."
if [[ "$(uname -m)" != "arm64" ]]; then
  printf '%s\n' 'This dual-arch release target requires an Apple Silicon build host with Xcode Universal SDK.' >&2
  exit 1
fi
bash tools/mclash_macos_release.sh --arch dual
