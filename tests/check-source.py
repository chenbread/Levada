#!/usr/bin/env python3
"""source.py reads a small made-up IPA correctly and refuses a damaged one."""
import hashlib
import pathlib
import plistlib
import sys
import tempfile
import zipfile

sys.path.insert(0, str(pathlib.Path(__file__).parent.parent / "scripts"))
from source import source

with tempfile.TemporaryDirectory() as d:
    path = pathlib.Path(d) / "t.ipa"
    info = {"CFBundleExecutable": "Madeira", "CFBundleName": "Levada", "CFBundleIdentifier": "a.b", "CFBundleVersion": "331",
            "CFBundleShortVersionString": "0.3.31.7", "MinimumOSVersion": "18.0", "NSCameraUsageDescription": "QR"}
    with zipfile.ZipFile(path, "w") as z:
        z.writestr("Payload/M.app/PlugIns/T.appex/Info.plist", plistlib.dumps({"CFBundleIdentifier": "wrong"}))
        z.writestr("Payload/M.app/Info.plist", plistlib.dumps(info, fmt=plistlib.FMT_BINARY))
        z.writestr("Payload/M.app/Madeira", b"\0code" + plistlib.dumps({"other": True}) + b"\0" +
                   plistlib.dumps({"get-task-allow": True, "com.x": True}) + b"\0")
    app = source(path, "https://x/levada.ipa", "https://x/apps.json")["apps"][0]
    v = app["versions"][0]
    assert (app["bundleIdentifier"], v["version"], v["buildVersion"], v["minOSVersion"]) == ("a.b", "0.3.31.7", "331", "18.0")
    assert v["size"] == path.stat().st_size and v["sha256"] == hashlib.sha256(path.read_bytes()).hexdigest()
    assert app["appPermissions"] == {"entitlements": ["com.x", "get-task-allow"], "privacy": {"NSCameraUsageDescription": "QR"}}
    path.write_bytes(path.read_bytes().replace(b"\0code", b"\0cOde", 1))
    try:
        source(path, "", "")
    except (SystemExit, zipfile.BadZipFile):
        pass
    else:
        raise AssertionError("a damaged IPA was accepted")
print("source.py: ok")
