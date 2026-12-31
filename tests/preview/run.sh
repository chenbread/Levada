#!/usr/bin/env bash
# Shows the shell in an iPad simulator with made-up games and takes pictures into $1 (Mac with Xcode, after scripts/apply.py).
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"; SHOTS="${1:-$ROOT/build/shots}"; mkdir -p "$SHOTS"
W="$(mktemp -d)"; ID=test.frameforge.preview
SDK="$(xcrun --sdk iphonesimulator --show-sdk-path)"
UDID="$(xcrun simctl list devices available -j | python3 -c '
import json,sys
pads=[(r,d) for r,l in json.load(sys.stdin)["devices"].items() if "iOS" in r for d in l if "iPad" in d["name"]]
pads.sort(key=lambda p:("11-inch" in p[1]["name"], p[0])); print(pads[-1][1]["udid"])')"
xcrun simctl boot "$UDID" 2>/dev/null || true; xcrun simctl bootstatus "$UDID" >/dev/null
xcrun swiftc -sdk "$SDK" -target arm64-apple-ios18.0-simulator -swift-version 5 -parse-as-library -suppress-warnings -o "$W/Preview" \
  "$ROOT"/overlay/FrameForge/*.swift "$ROOT/build/madeira/app/Madeira/MadeiraConfig.swift" "$ROOT/tests/preview/Stubs.swift"
for shape in LandscapeLeft Portrait; do
  A="$W/$shape/Preview.app"; mkdir -p "$A"; cp "$W/Preview" "$A/"
  xcrun xcstringstool compile "$ROOT/build/madeira/app/Madeira/Localizable.xcstrings" --output-directory "$A"
  python3 - "$A/Info.plist" $shape $ID <<'PY'
import plistlib, sys
o=["UIInterfaceOrientation"+sys.argv[2]]
plistlib.dump({"CFBundleIdentifier":sys.argv[3],"CFBundleExecutable":"Preview","CFBundleName":"Preview","CFBundlePackageType":"APPL","CFBundleVersion":"1",
 "CFBundleShortVersionString":"1","MinimumOSVersion":"18.0","UIDeviceFamily":[2],"UILaunchScreen":{},"UIRequiresFullScreen":True,"CFBundleDevelopmentRegion":"en",
 "UISupportedInterfaceOrientations":o,"UISupportedInterfaceOrientations~ipad":o},open(sys.argv[1],"wb"))
PY
  codesign -s - "$A" 2>/dev/null
  xcrun simctl install "$UDID" "$A"
  scenes="home library performance empty"; [[ $shape == Portrait ]] && scenes="home library"
  for s in $scenes; do
    SIMCTL_CHILD_FF_SCENE=$s xcrun simctl launch --terminate-running-process "$UDID" $ID -AppleLanguages "(zh-Hant)" -AppleLocale zh_TW >/dev/null
    sleep 6
    xcrun simctl io "$UDID" screenshot "$W/s.png" >/dev/null 2>&1
    [[ $shape == LandscapeLeft ]] && sips -r 90 "$W/s.png" >/dev/null
    sips -Z 1400 -s format jpeg -s formatOptions 60 "$W/s.png" --out "$SHOTS/$s-$shape.jpg" >/dev/null
  done
done
ls -l "$SHOTS"
