#!/usr/bin/env python3
"""Checks an applied tree: tests/check-apply.py [Madeira checkout]. No Xcode needed."""
import json, pathlib, re, subprocess, sys
ROOT = pathlib.Path(__file__).resolve().parent.parent
TREE = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else ROOT / "build/madeira")
APPLY = [sys.executable, str(ROOT / "scripts/apply.py"), str(TREE)]
problems = []
def check(ok, what):
    if not ok: problems.append(what)
def state():
    out = subprocess.run(["git", "-C", str(TREE), "diff", "HEAD"], capture_output=True, check=True).stdout
    return out, {p.name: p.read_bytes() for p in (TREE / "app/Madeira/Levada").iterdir()}

print(subprocess.run(APPLY, check=True, capture_output=True, text=True).stdout.strip())
first = state()
subprocess.run(APPLY, check=True, capture_output=True)
check(state() == first, "applying twice gives another result")
changed = subprocess.run(["git", "-C", str(TREE), "diff", "--name-only", "HEAD"], capture_output=True, text=True, check=True).stdout.split()
print("edited:", ", ".join(p.split("/")[-1] for p in changed))

project = (TREE / "app/Madeira.xcodeproj/project.pbxproj").read_text("utf-8")
for source in sorted((ROOT / "overlay/Levada").glob("*.swift")):
    n = source.name
    check(project.count(f'path = "Levada/{n}"') == 1, f"{n}: file reference")
    check(project.count(f"/* {n} in Sources */") == 2, f"{n}: build file and sources phase")
check(project.count("{") == project.count("}") and project.count("(") == project.count(")"), "project braces")
check(project.count('COMPILER_FLAGS = "-O2 -fno-strict-aliasing"') == 8, "eight optimised C files")
check(project.count('SWIFT_OPTIMIZATION_LEVEL = "-Onone"') >= 1, "Swift stays unoptimised by default")
ids = re.findall(r"^\t\t(\w+) /\* .*? \*/ = \{isa", project, re.M)
check(len(ids) == len(set(ids)), "an object id twice")

# Every text Levada shows is in the catalog, in Traditional Chinese, with the same placeholders.
table = json.loads((TREE / "app/Madeira/Localizable.xcstrings").read_text("utf-8"))["strings"]
used = set()
for path in [*(ROOT / "overlay/Levada").glob("*.swift"), ROOT / "scripts/apply.py"]:
    used |= set(re.findall(r'\bL\(\\?"((?:[^"\\])*)\\?"\)', path.read_text("utf-8")))
kinds = lambda text: sorted(re.sub(r"\d+\$", "", m) for m in re.findall(r"%(?:\d+\$)?(?:lld|[@df])", text))
for key in sorted(used):
    text = table.get(key, {}).get("localizations", {}).get("zh-Hant", {}).get("stringUnit", {}).get("value")
    check(text, f"no Traditional Chinese for {key!r}")
    if text: check(kinds(text) == kinds(key), f"placeholders of {key!r}")
own = set(json.loads((ROOT / "localization/levada.json").read_text("utf-8")))
check(own <= used, f"unused strings: {sorted(own - used)}")
missing = json.loads((ROOT / "localization/madeira-missing-zh-Hant.json").read_text("utf-8"))
swift = "\n".join(p.read_text("utf-8") for p in (TREE / "app/Madeira").glob("*.swift")).replace("\\u{201C}", "“").replace("\\u{201D}", "”").replace("\\u{2026}", "…")
for key, text in missing.items():
    # An interpolated value is %@ or %lld in the key.
    check(re.search('"' + r"\\\(.+?\)".join(map(re.escape, re.split("%lld|%@", key))) + '"', swift) or f'"{key}"' in swift, f"Madeira does not show {key!r}")
    check(kinds(text) == kinds(key), f"placeholders of {key!r}")
check(all("zh-Hant" in e.get("localizations", {}) for e in table.values()), "a string without Traditional Chinese")
print(f"{len(used)} Levada texts checked")
print("\n".join("FAIL " + p for p in problems) or "apply: all checks passed")
sys.exit(bool(problems))
