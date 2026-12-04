#!/usr/bin/env bash
set -euo pipefail
EXTRA_NODE_PATHS=""
for d in "$HOME"/.local/node-*/bin "$HOME"/.nvm/versions/node/*/bin; do
  if [[ -d "$d" ]]; then
    EXTRA_NODE_PATHS="${d}:${EXTRA_NODE_PATHS}"
  fi
done
export PATH="${HOME}/development/flutter/bin:${HOME}/fvm/default/bin:${EXTRA_NODE_PATHS}/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:${PATH:-}"
cd "$(dirname "$0")/.."
if [[ "$(uname -m)" != "arm64" ]]; then
  printf '%s\n' 'This dual-arch release target requires an Apple Silicon build host with Xcode Universal SDK.' >&2
  exit 1
fi
bash tools/mclash_macos_release.sh --arch dual
