#!/usr/bin/env python3
"""Checks that every string Portal shows is translated into every supported language.

1. Exports the strings the compiler extracts (xcodebuild -exportLocalizations) and fails on any that
   the String Catalogs lack: a new Text("…") without translations is caught here.
2. Every catalog key has a non-empty, translated value in each language, with the same format
   placeholders as the Italian source (plural forms included).

Run from the repository root: python3 -I Tools/check-localizations.py [--skip-export]
"""
import glob, html, json, re, subprocess, sys, tempfile

LANGUAGES = ["it", "en", "fr", "es", "ro", "de", "nl", "hu", "tr", "ja", "zh-Hans"]
CATALOGS = ["Portal/Resources/Localizable.xcstrings", "Portal/Resources/InfoPlist.xcstrings",
            "Portal/Resources/AppShortcuts.xcstrings"]
# Bundle names of the widget extension's generated Info.plist: never shown translated.
IGNORED_EXPORT = {"Portal/Resources/Other Resources/InfoPlist.xcstrings"}
errors = []


def placeholders(text):
    """Format arguments as a sorted list of types, positions dropped; %% and plural tokens ignored."""
    text = text.replace("%%", "")
    found = re.findall(r"%(?:\d+\$)?(@|lld|ld|d|lf|f|#@\w+@)", text)
    return sorted(f for f in found if not f.startswith("#@"))


def values(entry):
    """Every text a localization can show, with the number of plural arguments it substitutes."""
    if "stringUnit" in entry:
        yield entry["stringUnit"]
    if "stringSet" in entry:
        for value in entry["stringSet"].get("values", []):
            yield {"state": entry["stringSet"].get("state"), "value": value}
    for forms in entry.get("variations", {}).get("plural", {}).values():
        yield forms["stringUnit"]
    for sub in entry.get("substitutions", {}).values():
        for forms in sub["variations"]["plural"].values():
            yield forms["stringUnit"]


def check_catalog(path):
    data = json.load(open(path))
    count = 0
    for key, item in data["strings"].items():
        if item.get("extractionState") == "stale" or item.get("shouldTranslate") is False:
            continue
        count += 1
        expected = placeholders(key)
        for lang in LANGUAGES:
            entry = item.get("localizations", {}).get(lang)
            if entry is None:
                # Italian too: without its own value a key would show in English, the fallback language.
                errors.append(f"{path}: «{key}» has no {lang} translation")
                continue
            units = list(values(entry))
            if not units:
                errors.append(f"{path}: «{key}» [{lang}] is empty")
            for unit in units:
                value = unit.get("value", "")
                if unit.get("state") != "translated" or not value.strip():
                    errors.append(f"{path}: «{key}» [{lang}] is not translated")
            main = entry.get("stringUnit", {}).get("value")
            if "stringSet" in entry:
                for phrase in entry["stringSet"].get("values", []):
                    if "${applicationName}" not in phrase:
                        errors.append(f"{path}: «{key}» [{lang}] phrase lacks ${{applicationName}}")
            if main is not None and "substitutions" in entry:
                subs = entry["substitutions"]
                got = placeholders(main) + [s["formatSpecifier"] for s in subs.values()]
                if sorted(got) != expected:
                    errors.append(f"{path}: «{key}» [{lang}] placeholders {sorted(got)} ≠ {expected}")
            elif main is not None and placeholders(main) != expected:
                errors.append(f"{path}: «{key}» [{lang}] placeholders {placeholders(main)} ≠ {expected}")
            for form in entry.get("variations", {}).get("plural", {}).values():
                text = form["stringUnit"]["value"]
                # A singular form may spell the number out; it must not add arguments.
                if len(placeholders(text)) > len(expected):
                    errors.append(f"{path}: «{key}» [{lang}] plural form adds placeholders")
    return count


def check_export():
    """Every string the compiler extracts must already be in a catalog."""
    known = {}
    for path in CATALOGS:
        known[path] = set(json.load(open(path))["strings"])
    with tempfile.TemporaryDirectory() as folder:
        run = subprocess.run(["xcodebuild", "-exportLocalizations", "-project", "Portal.xcodeproj",
                              "-localizationPath", folder, "-exportLanguage", "en"],
                             capture_output=True, text=True)
        if run.returncode != 0:
            errors.append("xcodebuild -exportLocalizations failed:\n" + run.stderr[-2000:])
            return 0
        xliff = open(glob.glob(folder + "/**/*.xliff", recursive=True)[0]).read()
    exported = 0
    for original, body in re.findall(r'<file original="([^"]+)".*?<body>(.*?)</body>', xliff, re.S):
        if original in IGNORED_EXPORT:
            continue
        if original not in known:
            errors.append(f"unexpected localizable file {original}")
            continue
        for unit in re.findall(r'<trans-unit id="(.*?)"', body, re.S):
            exported += 1
            key = html.unescape(unit).split("|==|")[0]
            if key not in known[original]:
                errors.append(f"{original}: extracted string «{key}» is missing from the catalog")
    return exported


exported = 0 if "--skip-export" in sys.argv else check_export()
total = sum(check_catalog(path) for path in CATALOGS)
if errors:
    print("\n".join(errors[:80]))
    print(f"FAILED: {len(errors)} problem(s)")
    sys.exit(1)
print(f"LOCALIZATIONS COMPLETE: {total} strings × {len(LANGUAGES)} languages, {exported} extracted by the compiler")
