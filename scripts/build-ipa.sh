#!/usr/bin/env bash
# Builds dist/frameforge.ipa (unsigned, for SideStore, AltStore or Sideloadly). Needs a Mac with Xcode 26.6 or later
# and Homebrew; the first build compiles Wine, FEX, LLVM and DXMT and takes hours.
#   scripts/build-ipa.sh [--swift-optimized] [--bundle-id ID]
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MADEIRA="$ROOT/build/madeira"
"$ROOT/scripts/fetch-upstream.sh" "$MADEIRA"
python3 "$ROOT/scripts/apply.py" "$MADEIRA" "$@"
bash "$MADEIRA/tools/build-ipa.sh"
mkdir -p "$ROOT/dist"
cp "$MADEIRA/dist/Madeira.ipa" "$ROOT/dist/frameforge.ipa"
echo "Built $ROOT/dist/frameforge.ipa"
