#!/usr/bin/env python3
"""Writes the AltStore-format source that BariStore, SideStore and AltStore read, from a built IPA.

usage: source.py levada.ipa <address the IPA will have> <address the source will have> > apps.json
"""
import datetime
import hashlib
import json
import plistlib
import re
import sys
import zipfile

ICON = ("https://raw.githubusercontent.com/willfaust/madeira/7663830f65ff53692f8cdc972c0a254a3cda2813"
        "/app/Madeira/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png")
REPO = "https://github.com/chenbread/frameforge"


def entitlements(binary):
    """The entitlements in the ad-hoc signature: the last property list in the executable that asks for get-task-allow."""
    found = [p for p in re.findall(rb"<\?xml.*?</plist>", binary, re.S) if b"<key>get-task-allow</key>" in p]
    return sorted(plistlib.loads(found[-1])) if found else []


def source(path, ipa_url, source_url):
    with zipfile.ZipFile(path) as ipa:
        bad = ipa.testzip()
        if bad:
            raise SystemExit(f"{path}: {bad} is damaged")
        plist = next(n for n in ipa.namelist() if re.fullmatch(r"Payload/[^/]+\.app/Info\.plist", n))
        info = plistlib.loads(ipa.read(plist))
        rights = entitlements(ipa.read(plist.removesuffix("Info.plist") + info["CFBundleExecutable"]))
    with open(path, "rb") as f:
        digest = hashlib.file_digest(f, "sha256")
        size = f.tell()
    text = ("在 iPad 上玩你自己的 Steam 遊戲：Big Picture 介面、觸控與手把操作、依晶片調整的效能模式。以開源專案 Madeira 為基礎。\n\n"
            "需要 M2 以上的 iPad、iPadOS 26 以上，並開啟 JIT。這是測試版，尚未在實機上驗證。")
    version = {
        "version": info["CFBundleShortVersionString"],
        "buildVersion": info["CFBundleVersion"],
        "date": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "localizedDescription": "測試版。",
        "downloadURL": ipa_url,
        "size": size,
        "sha256": digest.hexdigest(),
        "minOSVersion": info["MinimumOSVersion"],
    }
    app = {
        "name": info.get("CFBundleDisplayName") or info["CFBundleName"],
        "bundleIdentifier": info["CFBundleIdentifier"],
        "developerName": "Levada",
        "subtitle": "在 iPad 上玩 Steam 遊戲",
        "localizedDescription": text,
        "iconURL": ICON,
        "tintColor": "#3DBDAF",
        "category": "games",
        "screenshots": [],
        "versions": [version],
        "appPermissions": {
            "entitlements": rights,
            "privacy": {k: v for k, v in sorted(info.items()) if re.fullmatch(r"NS\w+UsageDescription", k)},
        },
        # Older readers take the newest version from the app itself.
        "version": version["version"],
        "versionDate": version["date"],
        "downloadURL": ipa_url,
        "size": size,
    }
    return {"name": "Levada", "identifier": "io.github.chenbread.levada.source", "sourceURL": source_url,
            "iconURL": ICON, "website": REPO, "apps": [app], "news": []}


if __name__ == "__main__":
    if len(sys.argv) != 4:
        raise SystemExit(__doc__)
    json.dump(source(*sys.argv[1:]), sys.stdout, ensure_ascii=False, indent=2)
