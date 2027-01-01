#!/usr/bin/env python3
"""Turns a clean checkout of the pinned Madeira into Levada.

    scripts/apply.py [Madeira checkout, default build/madeira] [--swift-optimized] [--bundle-id ID]

Copies overlay/ into the app, registers the new files in the Xcode project, puts Levada's hooks into
Madeira's sources, and adds the strings. Every edit names the text it replaces and that text must stand
there exactly once; otherwise nothing is written. Running it again starts from the clean files, so the result is the same.
"""
import argparse, json, pathlib, re, shutil, subprocess, sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
APP = "app/Madeira/"
PROJECT = "app/Madeira.xcodeproj/project.pbxproj"

WINDOWS = "build/windows-runtime/"

# (file, what it is for, old, new)
EDITS = [
    (APP + "FluxLook.swift", "the shell's switch",
     "    @ObservedObject private var ready = NewLookGames.shared\n    @Environment(\\.scenePhase) private var scenePhase\n\n    var body: some View {\n"
     "        if FluxLook.allowed, consoleLook, !ready.all.isEmpty {\n",
     "    @ObservedObject private var ready = NewLookGames.shared\n    @Environment(\\.scenePhase) private var scenePhase\n"
     "    @AppStorage(LVSettings.shellKey) private var bigPictureShell = true   // (Levada) LVShell.swift\n\n    var body: some View {\n"
     "        if LVSettings.shellAvailable, bigPictureShell {\n"
     "            LVShell(enableJIT: enableJIT, open: open, play: play, refresh: refresh, top: top, add: add, tab: tab)\n"
     "                .navigationTitle(title)\n"
     "        } else if FluxLook.allowed, consoleLook, !ready.all.isEmpty {\n"),
    (APP + "Library.swift", "the launch's lines",
     "            let pairs = try MadeiraConfig.applyGame(gameConfigText)\n",
     "            let pairs = try MadeiraConfig.applyGame(LVLaunch.text(for: self))   // (Levada) the engine's lines, then this game's own\n"),
    (APP + "Library.swift", "the controller's B on the shell",
     "                else if lookTab == .library, LibraryHome.on, LibraryHomeModel.shared.section != .home { LibraryHomeModel.shared.section = .home }\n",
     "                else if lookTab == .library, LibraryHome.on, LibraryHomeModel.shared.section != .home { LibraryHomeModel.shared.section = .home }\n"
     "                else if lookTab == .library { LVShellModel.back() }   // (Levada)\n"),
    # Madeira writes this file for its own Big Picture entry; picked by hand it starts without that entry's settings and fails.
    (APP + "Library.swift", "Add Game does not list Big Picture's own start file",
     "LibraryModel.programExtensions.contains($0.pathExtension.lowercased())) && LibraryModel.relativeToDrive($0) != nil }\n",
     "LibraryModel.programExtensions.contains($0.pathExtension.lowercased())) && LibraryModel.relativeToDrive($0) != nil && $0.lastPathComponent != \"big-picture.bat\" }   // (Levada)\n"),
    # The ones added before that edit: each becomes the real Big Picture entry, which the home page's button opens.
    (APP + "Library.swift", "a hand-made Big Picture entry",
     "                entries = doc.entries\n",
     "                entries = doc.entries.map { var entry = $0   // (Levada)\n"
     "                    if entry.relativePath == \"big-picture.bat\", entry.bigPicture != true { entry.bigPicture = true; entry.launchMode = \"desktop\" }\n"
     "                    return entry }\n"),
    (APP + "AutoTune.swift", "how a run ended",
     "ending: AutoTuneCore.Ending) {\n        guard enabled, let windowsPath, !windowsPath.isEmpty, let url = logURL else { return }\n",
     "ending: AutoTuneCore.Ending) {\n        LVLaunch.ended(windowsPath, title: title, bad: ending != .played)   // (Levada) with fixes off too\n"
     "        guard enabled, let windowsPath, !windowsPath.isEmpty, let url = logURL else { return }\n"),
    (APP + "AutoTune.swift", "a run that took the app with it",
     "fields: [String: String]) {\n        guard enabled, let windowsPath, !windowsPath.isEmpty, let url = previousLogURL else { return }\n",
     "fields: [String: String]) {\n        LVLaunch.ended(windowsPath, title: title, bad: true)   // (Levada)\n"
     "        guard enabled, let windowsPath, !windowsPath.isEmpty, let url = previousLogURL else { return }\n"),
    (APP + "SettingsPages.swift", "the shell's setting",
     "    @AppStorage(LibraryHome.key) private var libraryHome = true\n",
     "    @AppStorage(LibraryHome.key) private var libraryHome = true\n"
     "    @AppStorage(LVSettings.shellKey) private var bigPictureShell = true   // (Levada)\n"),
    (APP + "SettingsPages.swift", "the shell's row",
     "        // (library-home) env.MADEIRA_LIBRARY_HOME = 0 takes the look and this row away.\n",
     "        if LVSettings.shellAvailable {   // (Levada)\n"
     "            Section {\n"
     "                Toggle(L(\"Big Picture library\"), isOn: $bigPictureShell).padToggle(\"ap-lv-shell\", $bigPictureShell)\n"
     "            } footer: {\n"
     "                Text(L(\"Levada's full-screen library. Turn it off for Madeira's own.\"))\n"
     "            }\n"
     "        }\n"
     "        // (library-home) env.MADEIRA_LIBRARY_HOME = 0 takes the look and this row away.\n"),
    # Madeira sends crash reports and run logs to its authors unless turned off. Those of a modified build are no use
    # to them, and nobody agreed to that here: off until the player turns it on in Settings > Logs.
    (APP + "CrashReports.swift", "crash reports off by default",
     "        get { UserDefaults.standard.object(forKey: onKey) as? Bool ?? true }\n",
     "        get { UserDefaults.standard.object(forKey: onKey) as? Bool ?? false }   // (Levada) was true\n"),
    # Madeira needs Xcode 27 for this one call (a TV as a second screen on iOS 27). With an older SDK it is left out, and the rest builds.
    (APP + "MadeiraApp.swift", "the iOS 27 SDK's call",
     "        registration = vc.registerSceneAccessory(UISceneAccessory.externalNonInteractive(sceneConfiguration: cfg))\n"
     "        LogStore.shared.log(\"[display] TV accessory registered (iOS 27)\")\n",
     "        #if LEVADA_SDK_27\n"
     "        registration = vc.registerSceneAccessory(UISceneAccessory.externalNonInteractive(sceneConfiguration: cfg))\n"
     "        LogStore.shared.log(\"[display] TV accessory registered (iOS 27)\")\n"
     "        #else\n"
     "        LogStore.shared.log(\"[display] TV accessory not registered: built without the iOS 27 SDK\")\n"
     "        #endif\n"),
    (PROJECT, "the iOS 27 SDK's condition",
     '\t\t\t\tSWIFT_ACTIVE_COMPILATION_CONDITIONS = "$(inherited) DEBUG";\n\t\t\t\tSWIFT_OPTIMIZATION_LEVEL = "-Onone";\n\t\t\t};\n\t\t\tname = Debug;\n\t\t};\n\t\tA8000002 /* Release */',
     '\t\t\t\tSWIFT_ACTIVE_COMPILATION_CONDITIONS = "$(inherited) DEBUG";\n\t\t\t\t"SWIFT_ACTIVE_COMPILATION_CONDITIONS[sdk=iphoneos27*]" = "$(inherited) DEBUG LEVADA_SDK_27";\n\t\t\t\tSWIFT_OPTIMIZATION_LEVEL = "-Onone";\n\t\t\t};\n\t\t\tname = Debug;\n\t\t};\n\t\tA8000002 /* Release */'),
    (APP + "Info.plist", "the app's name", "\t<key>CFBundleDisplayName</key>\n\t<string>Madeira</string>\n",
     "\t<key>CFBundleDisplayName</key>\n\t<string>Levada</string>\n"),
    # DXMT's source has an nvngx.dll that answers a game's DLSS calls with MetalFX's temporal scaler (Direct3D 11). Madeira
    # does not build it. It loads only for a game with "Report an NVIDIA GPU" on; NVIDIA's own library asks for either name.
    (WINDOWS + "build.sh", "DLSS through MetalFX: build it", " -Denable_nvapi=true ", " -Denable_nvapi=true -Denable_nvngx=true "),
    (WINDOWS + "build.sh", "DLSS through MetalFX: ship it", " 'nvapi/nvapi64.dll:nvapi64.dll'; do\n",
     " 'nvapi/nvapi64.dll:nvapi64.dll' \\\n                    'nvngx/nvngx.dll:nvngx.dll' 'nvngx/nvngx.dll:_nvngx.dll'; do\n"),
    (WINDOWS + "targets.py", "DLSS through MetalFX: whose files they are", "'winemetal.dll', 'nvapi64.dll'}", "'winemetal.dll', 'nvapi64.dll', 'nvngx.dll', '_nvngx.dll'}"),
    # Madeira installs its Chinese and Japanese fonts only for a game whose Windows language was picked by hand, so on a
    # Chinese iPad Steam's own Big Picture showed squares. Only the font: the code page stays the game's choice.
    (APP + "WineProcessBridge.m", "a font for the device's language",
     "    const struct madeira_game_locale *l = madeira_game_locale();\n    if (!l) return;\n    extern void ws_log",
     "    const struct madeira_game_locale *l = madeira_game_locale();\n"
     "    /* (Levada) no language picked: the device's */\n"
     "    NSString *device = NSLocale.preferredLanguages.firstObject;\n"
     "    for (unsigned i = 0; !l && i < sizeof madeira_game_locales / sizeof *madeira_game_locales; i++)\n"
     "        if (device && [device hasPrefix:[@(madeira_game_locales[i].id) substringToIndex:2]]) l = &madeira_game_locales[i];\n"
     "    if (!l) return;\n    extern void ws_log"),
    # An Unreal Engine 5 game holds 48 GB of addresses for itself. When Wine ran out of the rest it took all of the spare 8 GB, and
    # Metal, which can only use addresses nobody holds, then failed a 4 MB buffer ("Out of video memory"). Now 4 GB go to each.
    ("build/ntdll-unix/virtual_ios.c", "the spare 8 GB: half for Wine, half for Metal",
     "    if (t <= s || t - s < want) return 0;\n    mmap_add_reserved_area( (void *)lo, hi - lo );\n    ios_cage_holdback_live = 0;\n",
     "    if (t <= s || t - s < want) return 0;\n"
     "    /* (Levada) the upper 4 GB go back to the system, unless this request needs them */\n"
     "    const ULONG_PTR mid = IOS_CAGE_BASE + 0x100000000ULL;\n"
     "    if (s < mid && min( mid, t ) - s >= want && !munmap( (void *)mid, hi - mid ))\n"
     "    {\n"
     "        ios_va_release_note();\n"
     "        mmap_add_reserved_area( (void *)lo, mid - lo );\n"
     "        ios_cage_holdback_live = 0;\n"
     "        dprintf( 2, \"[cage] (Levada) holdback shared: [%p,%p) for the allocator, [%p,%p) for the system (request 0x%lx)\\n\",\n"
     "                 (void *)lo, (void *)mid, (void *)mid, (void *)hi, (unsigned long)want );\n"
     "        return 1;\n"
     "    }\n"
     "    mmap_add_reserved_area( (void *)lo, hi - lo );\n    ios_cage_holdback_live = 0;\n"),
    # Waiting for Wine to run out was too late: Metal, which shares the rest with it, can run out first. It then hands out a buffer
    # at address 0, and the GPU hangs. Such a game's own 48 GB are the sign, and they come before its first picture.
    # Not for a smaller hold: Red Dead Redemption 2 takes 9 GB this way, and its sign-in window needs the spare 8 GB whole.
    ("build/ntdll-unix/virtual_ios.c", "the spare 8 GB: shared as soon as a game has its 48 GB",
     "                        if (!st3)\n                        {\n                            *ret = pick2;\n                            *size_ptr = csz;\n",
     "                        if (!st3)\n                        {\n"
     "                            sigset_t sigset;   /* (Levada) */\n"
     "                            server_enter_uninterrupted_section( &virtual_mutex, &sigset );\n"
     "                            if (csz >= 0x800000000ULL) ios_cage_release_on_exhaustion( NULL, (void *)host_addr_space_limit, 0 );\n"
     "                            server_leave_uninterrupted_section( &virtual_mutex, &sigset );\n"
     "                            *ret = pick2;\n                            *size_ptr = csz;\n"),
    # Seen on an iPad Air (M2): without these lines the 48 GB are refused and no window comes; with them it opens one.
    (APP + "GameRecommendations.swift", "ALL PASSENGERS BUCKLE UP: its settings",
     "    /// SpaceEngine (Steam 314650, system\\SpaceEngine.exe, OpenGL). (spaceengine-list, Dec 21 2026)",
     "    /// (Levada) ALL PASSENGERS BUCKLE UP and its demo: see mecchaChameleon.\n"
     "    static let allPassengersBuckleUp = GameRecommendation(\n"
     "        id: \"all-passengers-buckle-up\", title: \"ALL PASSENGERS BUCKLE UP\", version: 1,\n"
     "        config: \"\"\"\n"
     "        # Recommended settings for ALL PASSENGERS BUCKLE UP.\n"
     "        # Reset to Recommended, at the bottom of the game's settings, brings them back.\n"
     "        env.MADEIRA_EC_HOOK_TRACE = 0\n"
     "        jumbo-mb = 49152\n"
     "        jumbo-first = 1\n"
     "        arena-mb = 4096\n"
     "        \"\"\")\n\n"
     "    /// SpaceEngine (Steam 314650, system\\SpaceEngine.exe, OpenGL). (spaceengine-list, Dec 21 2026)"),
    (APP + "GameRecommendations.swift", "ALL PASSENGERS BUCKLE UP: in the list",
     "                   programs: [\"penguinhotel-win64-shipping.exe\"], steamPrograms: [], list: mecchaChameleon),\n",
     "                   programs: [\"penguinhotel-win64-shipping.exe\"], steamPrograms: [], list: mecchaChameleon),\n"
     "        SteamTitle(appIDs: [5734740, 5303060], folders: [\"all passengers buckle up demo\"],   // (Levada)\n"
     "                   programs: [\"trashjet-win64-shipping.exe\"], steamPrograms: [], list: allPassengersBuckleUp),\n"),
    (APP + "TouchControlPresets.swift", "the touch layout row in the app's language",
     """(entry.controls?.isEmpty == false ? "This game's own" : "None"))""",
     """(entry.controls?.isEmpty == false ? L("This game's own") : L("None")))"""),
    (PROJECT, "Traditional Chinese", '\t\t\t\t"zh-Hans",\n\t\t\t);\n', '\t\t\t\t"zh-Hans",\n\t\t\t\t"zh-Hant",\n\t\t\t);\n'),
]

# Unpacking code with no part in running a game. The Debug configuration, the only one Madeira's authors ship,
# builds it without optimisation. Files that touch the JIT or Wine are left as they are.
OPTIMIZED = ["SwiftItch/itch_7z.c", "CabinetReader.c", "SwiftSteam/chunk_zip.c", "SwiftSteam/lzma_shim.c",
             "SwiftSteam/zstd_shim.c", "SwiftSteam/zstd_edu.c", "PrefixExtractor.c", "SwiftWCP/wcp_untar.c"]


class Files:
    """The clean text of each file, edited in memory and written only when every edit fitted."""
    def __init__(self, root):
        self.root, self.text, self.problems = root, {}, []

    def get(self, name):
        if name not in self.text:
            done = subprocess.run(["git", "-C", str(self.root), "show", "HEAD:" + name], capture_output=True)
            if done.returncode:
                sys.exit(f"{name} is not in this Madeira: {done.stderr.decode().strip()}")
            self.text[name] = done.stdout.decode("utf-8")
        return self.text[name]

    def replace(self, name, why, old, new):
        count = self.get(name).count(old)
        if count != 1:
            self.problems.append(f"{name}: {why}: its place was found {count} times, not once")
        else:
            self.text[name] = self.text[name].replace(old, new)


def register(files, names):
    """Adds overlay sources to the app target, beside LibraryHome.swift."""
    build = "\t\tA1005B04 /* LibraryHome.swift in Sources */ = {isa = PBXBuildFile; fileRef = A2005B04 /* LibraryHome.swift */; };\n"
    ref = ('\t\tA2005B04 /* LibraryHome.swift */ = {isa = PBXFileReference; lastKnownFileType = sourcecode.swift; '
           'name = "LibraryHome.swift"; path = "LibraryHome.swift"; sourceTree = "<group>"; };\n')
    group, phase = "\t\t\t\tA2005B04 /* LibraryHome.swift */,\n", "\t\t\t\tA1005B04 /* LibraryHome.swift in Sources */,\n"
    more = {build: "", ref: "", group: "", phase: ""}
    for i, name in enumerate(names):
        b, r = f"A1FF{i:04X}", f"A2FF{i:04X}"
        if b in files.get(PROJECT) or r in files.get(PROJECT):
            files.problems.append(f"{PROJECT}: the id {b} is taken")
        more[build] += f"\t\t{b} /* {name} in Sources */ = {{isa = PBXBuildFile; fileRef = {r} /* {name} */; }};\n"
        more[ref] += f'\t\t{r} /* {name} */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; name = "{name}"; path = "Levada/{name}"; sourceTree = "<group>"; }};\n'
        more[group] += f"\t\t\t\t{r} /* {name} */,\n"
        more[phase] += f"\t\t\t\t{b} /* {name} in Sources */,\n"
    for old, extra in more.items():
        files.replace(PROJECT, "adding sources", old, old + extra)


def optimise(files, swift):
    for name in OPTIMIZED:
        base = re.escape(name.split("/")[-1])
        found = re.findall(r"\t\t\w+ /\* " + re.escape(name) + r" in Sources \*/ = \{isa = PBXBuildFile; fileRef = \w+ /\* " + base + r" \*/; \};\n", files.get(PROJECT))
        if len(found) != 1:
            files.problems.append(f"{PROJECT}: {name}: found {len(found)} times, not once")
            continue
        files.replace(PROJECT, name, found[0], found[0].replace("; };\n", '; settings = {COMPILER_FLAGS = "-O2 -fno-strict-aliasing"; }; };\n'))
    if swift:
        files.replace(PROJECT, "Swift optimisation", '\t\t\t\tSWIFT_OPTIMIZATION_LEVEL = "-Onone";\n\t\t\t};\n\t\t\tname = Debug;\n\t\t};\n\t\tA8000002 /* Release */',
                      '\t\t\t\tSWIFT_OPTIMIZATION_LEVEL = "-O";\n\t\t\t};\n\t\t\tname = Debug;\n\t\t};\n\t\tA8000002 /* Release */')


def strings(files):
    """Traditional Chinese for all of Madeira, and Levada's own strings."""
    name = APP + "Localizable.xcstrings"
    catalog = json.loads(files.get(name))
    table = catalog["strings"]
    hant = json.loads((ROOT / "localization/madeira-zh-Hant.json").read_text("utf-8"))
    own = json.loads((ROOT / "localization/levada.json").read_text("utf-8"))
    unit = lambda value: {"stringUnit": {"state": "translated", "value": value}}
    for key, value in hant.items():
        if key in table:
            table[key]["localizations"]["zh-Hant"] = unit(value)
    # Texts Madeira shows but never put in its catalog.
    for key, value in json.loads((ROOT / "localization/madeira-missing-zh-Hant.json").read_text("utf-8")).items():
        table.setdefault(key, {}).setdefault("localizations", {}).setdefault("zh-Hant", unit(value))
    for key, values in own.items():
        entry = table.setdefault(key, {}).setdefault("localizations", {})
        for language, value in values.items():
            entry.setdefault(language, unit(value))
    catalog["strings"] = dict(sorted(table.items()))
    files.text[name] = json.dumps(catalog, ensure_ascii=False, indent=2) + "\n"
    return len(table), sum("zh-Hant" in e.get("localizations", {}) for e in table.values())


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("madeira", nargs="?", default=str(ROOT / "build/madeira"))
    parser.add_argument("--swift-optimized", action="store_true", help="build the app's Swift with -O (not tried on a device)")
    parser.add_argument("--bundle-id", default="io.github.chenbread.levada")
    args = parser.parse_args()
    if not re.fullmatch(r"[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+", args.bundle_id):
        sys.exit("--bundle-id: letters, digits, dots and hyphens only")
    root = pathlib.Path(args.madeira).resolve()
    pin = dict(line.split("=", 1) for line in (ROOT / "upstream.env").read_text().splitlines() if "=" in line and not line.startswith("#"))
    head = subprocess.run(["git", "-C", str(root), "rev-parse", "HEAD"], capture_output=True, text=True).stdout.strip()
    if head != pin["MADEIRA_COMMIT"]:
        sys.exit(f"{root} is at {head or 'no commit'}, not the pinned {pin['MADEIRA_COMMIT']}. Run scripts/fetch-upstream.sh.")

    files = Files(root)
    sources = sorted((ROOT / "overlay/Levada").glob("*.swift"))
    for edit in EDITS:
        files.replace(*edit)
    register(files, [p.name for p in sources])
    optimise(files, args.swift_optimized)
    old_id = "MADEIRA_BUNDLE_IDENTIFIER = com.willfaust.madeora;"
    if files.get(PROJECT).count(old_id) != 2:
        files.problems.append(f"{PROJECT}: the bundle id")
    files.text[PROJECT] = files.text[PROJECT].replace(old_id, f"MADEIRA_BUNDLE_IDENTIFIER = {args.bundle_id};")
    total, chinese = strings(files)
    if files.problems:
        sys.exit("Nothing was changed. This Madeira does not match:\n  " + "\n  ".join(files.problems))

    for name, text in files.text.items():
        (root / name).write_text(text, encoding="utf-8", newline="")
    target = root / APP / "Levada"
    shutil.rmtree(target, ignore_errors=True)
    shutil.copytree(ROOT / "overlay/Levada", target)
    print(f"Levada applied: {len(sources)} sources, {len(files.text)} files edited, {chinese} of {total} strings in Traditional Chinese"
          + (", Swift optimised" if args.swift_optimized else ""))


if __name__ == "__main__":
    main()
