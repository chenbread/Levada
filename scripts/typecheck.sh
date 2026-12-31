#!/usr/bin/env bash
# Type-checks the whole patched app against the iOS SDK (Mac with Xcode). Minutes, not hours: no Wine, FEX or DXMT.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP="${1:-$ROOT/build/madeira}/app"
OUT="$(mktemp -d)"; trap 'rm -rf "$OUT"' EXIT
xcodebuild -version
xcodebuild -list -project "$APP/Madeira.xcodeproj" >/dev/null
SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
# The app target's sources, as the project lists them.
python3 - "$APP" > "$OUT/sources" <<'PY'
import json, os, subprocess, sys
app = sys.argv[1]
o = json.loads(subprocess.run(["plutil", "-convert", "json", "-o", "-", app + "/Madeira.xcodeproj/project.pbxproj"], capture_output=True, check=True).stdout)["objects"]
target = next(t for t in o.values() if t["isa"] == "PBXNativeTarget" and t["name"] == "Madeira")
phase = next(o[p] for p in target["buildPhases"] if o[p]["isa"] == "PBXSourcesBuildPhase")
for build in phase["files"]:
    ref = o[o[build]["fileRef"]]
    if ref["path"].endswith(".swift"):
        # Groups carry no folder of their own beyond the app's.
        path = next((p for p in (f"{app}/Madeira/{ref['path']}", f"{app}/{ref['path']}") if os.path.exists(p)), None)
        if not path: sys.exit("not found: " + ref["path"])
        print(json.dumps(path))
PY
echo "$(wc -l < "$OUT/sources") Swift sources"
NEW=(); [[ "$(xcrun --sdk iphoneos --show-sdk-version)" == 27* ]] && NEW=(-D FRAMEFORGE_SDK_27)   # as the project does
xcrun swiftc -typecheck -sdk "$SDK" -target arm64-apple-ios18.0 -swift-version 5 -D DEBUG ${NEW[@]+"${NEW[@]}"} -suppress-warnings \
  -module-name Madeira -import-objc-header "$APP/Madeira/Madeira-Bridging-Header.h" -I "$APP/Madeira" "@$OUT/sources"
for f in SwiftItch/itch_7z.c CabinetReader.c SwiftSteam/chunk_zip.c SwiftSteam/lzma_shim.c SwiftSteam/zstd_shim.c \
         SwiftSteam/zstd_edu.c PrefixExtractor.c SwiftWCP/wcp_untar.c; do
  xcrun clang -c -O2 -fno-strict-aliasing -w -isysroot "$SDK" -target arm64-apple-ios18.0 "$APP/Madeira/$f" -o "$OUT/x.o"
done
echo "type check passed"
