#!/usr/bin/env bash
# Compiles frameforge's pure logic with Madeira's own config parser and runs its checks (macOS or Linux, needs swiftc).
#   tests/run.sh [Madeira checkout, default build/madeira]
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MADEIRA="${1:-$ROOT/build/madeira}"
CONFIG="$MADEIRA/app/Madeira/MadeiraConfig.swift"
[[ -f "$CONFIG" ]] || { echo "No Madeira at $MADEIRA. Run scripts/fetch-upstream.sh first." >&2; exit 1; }
OUT="$(mktemp -d)"; trap 'rm -rf "$OUT"' EXIT
swiftc -swift-version 5 -suppress-warnings -o "$OUT/check" \
  "$ROOT/overlay/FrameForge/FFPerformanceCore.swift" "$ROOT/overlay/FrameForge/FFLibraryCore.swift" "$CONFIG" "$ROOT/tests/main.swift"
"$OUT/check"
