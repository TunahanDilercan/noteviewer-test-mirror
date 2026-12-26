#!/usr/bin/env python3
"""What App Review or the upload would refuse, checked before a build is made (docs/29).

Usage: python -X utf8 scripts/release_check.py [--offline] [--pictures FOLDER]
Exit code 1 when something must be fixed. It checks what the repository can show; what only
the owner can fill in App Store Connect is listed in docs/29.
"""
import json
import plistlib
import re
import subprocess
import sys
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LOWEST_XCODE = 27  # Apple refuses uploads built with an older one from April 2027 (ITMS-90725)
STORE_VERSION = "1.0"  # the version App Store Connect waits for
NOTES_LIMIT = 4000
SIZES = {"iphone": (1320, 2868), "ipad": (2064, 2752)}
problems = []
passed = 0


def expect(ok, what):
    global passed
    if ok:
        passed += 1
    else:
        problems.append(what)


def read(path):
    return (ROOT / path).read_text(encoding="utf-8")


def plist(path):
    return plistlib.loads((ROOT / path).read_bytes())


def setting(path, name):
    found = re.search(rf"^{name}\s*=\s*(.*?)\s*$", read(path), re.M)
    return found.group(1).replace("$()", "") if found else ""


def build_settings():
    version = setting("Config/Version.xcconfig", "MARKETING_VERSION")
    expect(version == STORE_VERSION, f"version is {version}, the store expects {STORE_VERSION}")
    expect(setting("Config/Release.xcconfig", "VALIDATE_PRODUCT") == "YES", "VALIDATE_PRODUCT is off")
    app, extension = plist("App/Info.plist"), plist("ShareExtension/Info.plist")
    expect(app.get("ITSAppUsesNonExemptEncryption") is False, "no encryption statement")
    for info in (app, extension):
        expect(info["CFBundleShortVersionString"] == "$(MARKETING_VERSION)", "version is not shared")
        expect(info["CFBundleVersion"] == "$(CURRENT_PROJECT_VERSION)", "build number is not shared")
    codes = json.loads(read("Config/languages.json"))["languages"]
    expect(set(app["CFBundleLocalizations"]) == set(codes),
           "Info.plist and languages.json name different languages")
    rule = str(extension["NSExtension"]["NSExtensionAttributes"]["NSExtensionActivationRule"])
    expect("TRUEPREDICATE" not in rule, "the extension takes everything")


def trial_notes():
    base = read("Config/Base.xcconfig")
    expect(setting("Config/Base.xcconfig", "TRIAL_NOTES") == "NO", "the store build carries trial notes")
    expect("TRIAL_NOTES" not in read("Config/Release.xcconfig"), "Release switches trial notes")
    expect(base.index("TRIAL_NOTES = NO") < base.index("BuildNumber.xcconfig\""),
           "a beta cannot switch the trial notes on")


def toolchain():
    tested = re.search(r"^VERSION=(\S+)$", read("scripts/ci/select_xcode.sh"), re.M).group(1)
    signing = next(p for p in ROOT.glob("*.yaml") if "\n  beta:\n" in p.read_text(encoding="utf-8"))
    beta = signing.read_text(encoding="utf-8").split("\n  beta:\n", 1)[1]
    signed = re.search(r"^ +xcode: (\S+)$", beta, re.M).group(1)
    expect(signed == tested, f"signed with Xcode {signed}, tested with {tested}")
    expect(int(signed.split(".")[0]) >= LOWEST_XCODE, f"Xcode {signed} is too old for the store")
    for path in sorted((ROOT / "scripts/public").glob("*.yml")):
        text = path.read_text(encoding="utf-8")
        if path.name != "pictures.yml" and "xcodegen generate" in text:
            expect("select_xcode.sh" in text, f"{path.name} chooses its own Xcode")


def privacy():
    files = [ROOT / f"{part}/Resources/PrivacyInfo.xcprivacy" for part in ("App", "ShareExtension")]
    expect(files[0].read_bytes() == files[1].read_bytes(), "the two privacy manifests differ")
    manifest = plistlib.loads(files[0].read_bytes())
    expect(manifest["NSPrivacyTracking"] is False, "tracking is declared")
    expect(manifest["NSPrivacyCollectedDataTypes"] == [], "collected data is declared")
    code = "\n".join(p.read_text(encoding="utf-8") for p in sources())
    for name in ("URLSession", "ATTrackingManager", "ASIdentifierManager", "import WebRTC"):
        expect(name not in code, f"{name} in the code: the privacy answers say otherwise")
    for name in ("PHPhotoLibrary", "AVCaptureDevice", "CLLocationManager", "CNContactStore"):
        expect(name not in code, f"{name} needs a purpose string")


def sources():
    for folder in ("App", "ShareExtension", "Packages"):
        for path in (ROOT / folder).rglob("*.swift"):
            if "Tests" not in path.parts and ".build" not in path.parts:
                yield path


def store_pages():
    return [p for p in sorted((ROOT / "docs/magaza").glob("*.md")) if p.stem != "README"]


def hidden_features():
    support = read("App/Shared/UITestSupport.swift")
    expect(re.search(r"#if DEBUG\s+ProcessInfo\.processInfo\.arguments\s+#else\s+\[\]", support),
           "the store build reads test arguments")
    others = [p.name for p in sources()
              if "processInfo.arguments" in p.read_text(encoding="utf-8")
              and p.name != "UITestSupport.swift"]
    expect(not others, f"launch arguments read in {others}")
    private = [p.name for p in sources()
               if re.search(r"NSSelectorFromString|value\(forKey: \"_|App-Prefs|prefs:root",
                            p.read_text(encoding="utf-8"))]
    expect(not private, f"looks like private API: {private}")


def english():
    """Every English text the app shows."""
    found = set()
    for path in (ROOT / "App/Resources/Localization").glob("*.xcstrings"):
        for entry in json.loads(path.read_text(encoding="utf-8"))["strings"].values():
            unit = entry.get("localizations", {}).get("en", {}).get("stringUnit", {})
            found.add(unit.get("value", ""))
    return found


def texts():
    words = re.compile(r"lorem ipsum|coming soon|\bTBD\b|\bFIXME\b|xxx", re.I)
    for path in (ROOT / "App/Resources/Localization").glob("*.xcstrings"):
        strings = json.loads(path.read_text(encoding="utf-8"))["strings"]
        for key, entry in strings.items():
            value = json.dumps(entry.get("localizations", {}).get("en", {}))
            expect(not words.search(value), f"placeholder in {path.name}: {key}")
    pages = subprocess.run([sys.executable, "-X", "utf8", ROOT / "scripts/store_check.py"],
                           capture_output=True, text=True, encoding="utf-8")
    expect(pages.returncode == 0, "store_check.py reports mistakes")
    notes = re.search(r"```text\n(.*?)```", read("docs/29-inceleme-hazirligi.md"), re.S)
    length = len(notes.group(1)) if notes else 0
    expect(0 < length <= NOTES_LIMIT, f"review notes: {length} of {NOTES_LIMIT} characters")
    shown = english()
    for name in re.findall(r'"([^"\n]+)"', notes.group(1) if notes else ""):
        expect(name in shown, f'review notes name "{name}", the app does not show it')
    # SharedFileName leaves this much room: 255 bytes less 180, ".pdf" and " (2)".
    reader = json.loads(read("App/Resources/Localization/Reader.xcstrings"))["strings"]
    for code, entry in reader["inkMarkedFilename"]["localizations"].items():
        added = len(entry["stringUnit"]["value"].replace("%@", "").encode())
        expect(added <= 67, f"inkMarkedFilename in {code}: {added} bytes make the name too long")
    # Prices and "free" belong in no store text while nothing is sold.
    for path in store_pages():
        expect(not re.search(r"\$\s?\d|\d\s?[€₺£¥]", path.read_text(encoding="utf-8")),
               f"a price in {path.name}")


def addresses():
    policy = setting("Config/Identifiers.xcconfig", "PRIVACY_POLICY_URL")
    mail = setting("Config/Identifiers.xcconfig", "SUPPORT_EMAIL")
    base = policy.removesuffix("privacy/")
    for url in (policy, base, base + "support/"):
        try:
            with urllib.request.urlopen(url, timeout=20) as reply:
                page = reply.read().decode("utf-8")
                expect(reply.status == 200 and reply.url == url, f"{url} moved to {reply.url}")
                expect("Noteviewer" in page, f"{url} does not name the app")
                if url != base:
                    expect(mail in page, f"{url} does not show {mail}")
        except OSError as error:
            expect(False, f"{url}: {error}")


def picture_size(path):
    data = path.read_bytes()[:26]
    size = int.from_bytes(data[16:20], "big"), int.from_bytes(data[20:24], "big")
    return size, data[25] in (4, 6)


def pictures(folder):
    """FOLDER/<locale>/<iphone|ipad>/N.png: size, no transparency, at least three each."""
    for page in store_pages():
        for device, wanted in SIZES.items():
            files = sorted((Path(folder) / page.stem / device).glob("*.png"))
            expect(3 <= len(files) <= 10, f"{page.stem}: {len(files)} {device} pictures")
            for file in files:
                size, transparent = picture_size(file)
                expect(size == wanted, f"{file}: {size}, not {wanted}")
                expect(not transparent, f"{file} has transparency")


def main():
    arguments = sys.argv[1:]
    for check in (build_settings, trial_notes, toolchain, privacy, hidden_features, texts):
        check()
    if "--offline" not in arguments:
        addresses()
    if "--pictures" in arguments:
        pictures(arguments[arguments.index("--pictures") + 1])
    print(f"release_check: {passed} passed, {len(problems)} to fix")
    for problem in problems:
        print(" -", problem)
    sys.exit(1 if problems else 0)


main()
