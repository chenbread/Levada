#!/usr/bin/env bash
# Checks out the pinned Madeira into build/madeira (or $1). Submodules (Wine, FEX, DXMT: several GB) are left to build-ipa.sh.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../upstream.env
. "$ROOT/upstream.env"
DEST="${1:-$ROOT/build/madeira}"
if [[ ! -d "$DEST/.git" ]]; then
  mkdir -p "$DEST"
  git -C "$DEST" init -q
  git -C "$DEST" remote add origin "$MADEIRA_URL"
fi
if [[ "$(git -C "$DEST" rev-parse -q --verify HEAD 2>/dev/null || true)" != "$MADEIRA_COMMIT" ]]; then
  git -C "$DEST" fetch -q --depth 1 origin "$MADEIRA_COMMIT"
  git -C "$DEST" checkout -q --force FETCH_HEAD
fi
echo "Madeira $(git -C "$DEST" rev-parse --short HEAD) in $DEST"
