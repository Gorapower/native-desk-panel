#!/usr/bin/env python3
"""Keeps the app's string catalog in step with the Swift sources (DS-21, see AGENTS.md › Localization).

    Tools/l10n/l10n.py check              every text in the sources is in the catalog in all 24 languages, with the
                                          same placeholders; no source text breaks the rules below (exit 1 if not)
    Tools/l10n/l10n.py keys               list the texts the sources use, with where (file:line)
    Tools/l10n/l10n.py missing [-o F]     write the texts that still need translations as JSON {key: [languages]}
    Tools/l10n/l10n.py apply F [F ...]    merge translation files {"<lang>": {"<key>": "<text>"}} into the catalog,
                                          add new keys, and drop keys no source uses any more

What counts as a text (the same rules `LocalizationCatalogTests` enforces):

- `L("…")` (translated now) or `LT("…")` (kept as a `LocalizedText`, translated by `L(_:)` where it is shown) anywhere
  (DeskPanelKit, the app, the Share extension). `\\(value)` becomes `%@`, or `%1$@`, `%2$@`, … when
  there are several, and a `%` next to them is written `%%` (as `LocalizedText` builds the key).
- A plain string literal that is the whole first argument of a SwiftUI view or modifier that localizes it:
  `Text("…")`, `Button("…", …)`, `Label("…", systemImage: …)`, `.navigationTitle("…")`, `.accessibilityLabel("…")`, …
  (`SWIFTUI_APIS`). Such a literal must not interpolate: use `Text(L("… \\(x)"))`, or `Text(verbatim:)` for text that
  is not language (numbers, units, symbols).

Texts without a letter (`"•"`, `"—"`) need no translation and are skipped.
"""
from __future__ import annotations

import argparse
import json
import re
import sys
from collections import OrderedDict
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CATALOG = ROOT / "App/Resources/Localizable.xcstrings"
SOURCES = [
    ROOT / "App/Sources",
    ROOT / "App/Shared",
    ROOT / "ShareExtension",
    ROOT / "Packages/DeskPanelKit/Sources",
]
# The source language is the key itself; these are the other 23 (the PhoneBox panel's 24, as lproj names).
LANGUAGES = [
    "tr", "de", "fr", "es", "it", "pt-PT", "pt-BR", "ro", "nl", "pl", "ru",
    "el", "vi", "zh-Hans", "ja", "ko", "id", "th", "uk", "hi", "cs", "ar", "zh-Hant",
]
SWIFTUI_APIS = {
    "Text", "Button", "Label", "Toggle", "Section", "Picker", "TextField", "SecureField", "Stepper", "Link", "Menu",
    "LabeledContent", "ContentUnavailableView", "DisclosureGroup", "GroupBox", "ProgressView", "ControlGroup",
    "NavigationLink", "Tab",
    ".navigationTitle", ".navigationSubtitle", ".accessibilityLabel", ".accessibilityHint", ".accessibilityValue",
    ".help", ".alert", ".confirmationDialog", ".badge",
}
LETTER = re.compile(r"[^\W\d_]", re.UNICODE)


class Literal:
    __slots__ = ("parts", "start", "end", "line", "multiline", "raw")

    def __init__(self, parts, start, end, line, multiline, raw):
        self.parts = parts  # list of ("text", str) | ("arg", str)
        self.start, self.end, self.line, self.multiline, self.raw = start, end, line, multiline, raw

    @property
    def interpolated(self) -> bool:
        return any(kind == "arg" for kind, _ in self.parts)

    def key(self) -> str:
        args = sum(1 for kind, _ in self.parts if kind == "arg")
        out, n = [], 0
        for kind, value in self.parts:
            if kind == "text":
                out.append(value if args == 0 else value.replace("%", "%%"))
            else:
                n += 1
                out.append("%@" if args == 1 else f"%{n}$@")
        return "".join(out)


ESCAPES = {"n": "\n", "t": "\t", "r": "\r", "0": "\0", '"': '"', "'": "'", "\\": "\\"}


def scan(src: str):
    """Yields every string literal in a Swift file, skipping comments. Interpolations are scanned for nested
    literals too (they are yielded as well)."""
    i, n, line = 0, len(src), 1
    out = []

    def read_literal(i, line):
        # at a '#'* '"' start
        hashes = 0
        while src[i] == "#":
            hashes += 1
            i += 1
        start_quote = i
        multiline = src.startswith('"""', i)
        i += 3 if multiline else 1
        close = ('"""' if multiline else '"') + "#" * hashes
        esc = "\\" + "#" * hashes
        parts, buf = [], []
        while i < n:
            if src.startswith(close, i):
                i += len(close)
                break
            if src.startswith(esc, i):
                j = i + len(esc)
                c = src[j] if j < n else ""
                if c == "(":
                    # interpolation: find the matching paren, scanning nested literals
                    depth, k = 1, j + 1
                    expr_start = k
                    while k < n and depth:
                        if src[k] == '"' or (src[k] == "#" and re.match(r'#+"', src[k:])):
                            lit, k, line = read_literal(k, line)
                            out.append(lit)
                            continue
                        if src[k] == "(":
                            depth += 1
                        elif src[k] == ")":
                            depth -= 1
                        elif src[k] == "\n":
                            line += 1
                        k += 1
                    if buf:
                        parts.append(("text", "".join(buf)))
                        buf = []
                    parts.append(("arg", src[expr_start:k - 1]))
                    i = k
                    continue
                if c == "u" and src.startswith("{", j + 1):
                    end = src.index("}", j)
                    buf.append(chr(int(src[j + 2:end], 16)))
                    i = end + 1
                    continue
                if c == "\n":  # line continuation in a multi-line literal
                    line += 1
                    i = j + 1
                    continue
                buf.append(ESCAPES.get(c, c))
                i = j + 1
                continue
            if src[i] == "\n":
                line += 1
            buf.append(src[i])
            i += 1
        if buf:
            parts.append(("text", "".join(buf)))
        return Literal(parts, start_quote - hashes, i, line, multiline, hashes > 0), i, line

    while i < n:
        c = src[i]
        if src.startswith("//", i):
            j = src.find("\n", i)
            i = n if j < 0 else j
            continue
        if src.startswith("/*", i):
            depth, i = 1, i + 2
            while i < n and depth:
                if src.startswith("/*", i):
                    depth += 1
                    i += 2
                elif src.startswith("*/", i):
                    depth -= 1
                    i += 2
                else:
                    if src[i] == "\n":
                        line += 1
                    i += 1
            continue
        if c == '"' or (c == "#" and re.match(r'#+"', src[i:i + 8])):
            start_line = line
            lit, i, line = read_literal(i, line)
            lit.line = start_line
            out.append(lit)
            continue
        if c == "\n":
            line += 1
        i += 1
    return out


CALL_BEFORE = re.compile(r"(\.?[A-Za-z_][A-Za-z0-9_]*)\s*\(\s*$")


def classify(src: str, lit: Literal):
    """'L' for an L("…") argument, 'ui' for a whole first argument of a localizing SwiftUI API, else None."""
    before = src[max(0, lit.start - 80):lit.start]
    m = CALL_BEFORE.search(before)
    if not m:
        return None
    after = src[lit.end:].lstrip()
    if not after or after[0] not in "),":
        return None
    name = m.group(1)
    if name in ("L", "LT"):
        return "L"
    if name in SWIFTUI_APIS:
        return "ui"
    return None


def swift_files():
    for root in SOURCES:
        if root.exists():
            yield from sorted(root.rglob("*.swift"))


def extract():
    """Returns ({key: [where, ...]}, [problems])."""
    keys: "OrderedDict[str, list[str]]" = OrderedDict()
    problems = []
    for path in swift_files():
        src = path.read_text(encoding="utf-8")
        rel = path.relative_to(ROOT)
        for lit in scan(src):
            kind = classify(src, lit)
            if kind is None:
                continue
            where = f"{rel}:{lit.line}"
            if kind == "ui" and lit.interpolated:
                problems.append(f"{where}: interpolated text in a SwiftUI view; use L(\"…\") or Text(verbatim:)")
                continue
            if lit.multiline:
                problems.append(f"{where}: multi-line literal as a localized text; use a one-line literal")
                continue
            key = lit.key()
            if not LETTER.search(key):
                continue
            keys.setdefault(key, []).append(where)
    return keys, problems


def placeholders(text: str):
    """The argument numbers of the %@ / %n$@ placeholders, sorted; -1 for any other % directive."""
    result, nxt, i = [], 1, 0
    while i < len(text):
        if text[i] != "%":
            i += 1
            continue
        rest = text[i + 1:]
        if rest.startswith("%"):
            i += 2
            continue
        if rest.startswith("@"):
            result.append(nxt)
            nxt += 1
            i += 2
            continue
        m = re.match(r"(\d+)\$@", rest)
        if m:
            result.append(int(m.group(1)))
            i += 1 + len(m.group(0))
            continue
        result.append(-1)
        i += 1
    return sorted(result)


def arguments(text: str):
    """The %@ / %n$@ placeholders only (what a translation must keep)."""
    return [p for p in placeholders(text) if p > 0]


def load_catalog():
    if CATALOG.exists():
        return json.loads(CATALOG.read_text(encoding="utf-8"))
    return {"sourceLanguage": "en", "strings": {}, "version": "1.0"}


def save_catalog(catalog):
    strings = catalog["strings"]
    ordered = OrderedDict()
    for key in sorted(strings, key=lambda k: (k.lower(), k)):
        entry = strings[key]
        locs = entry.get("localizations", {})
        entry = OrderedDict([("extractionState", "manual"),
                             ("localizations", OrderedDict((l, locs[l]) for l in sorted(locs)))])
        ordered[key] = entry
    catalog = OrderedDict([("sourceLanguage", "en"), ("strings", ordered), ("version", "1.0")])
    CATALOG.parent.mkdir(parents=True, exist_ok=True)
    CATALOG.write_text(json.dumps(catalog, ensure_ascii=False, indent=2, separators=(",", " : ")) + "\n",
                       encoding="utf-8")


def translation(entry, lang):
    unit = entry.get("localizations", {}).get(lang, {}).get("stringUnit")
    if unit and unit.get("state") == "translated" and isinstance(unit.get("value"), str) and unit["value"]:
        return unit["value"]
    return None


def check_catalog(catalog, keys):
    errors = []
    strings = catalog.get("strings", {})
    for key, where in keys.items():
        entry = strings.get(key)
        if entry is None:
            errors.append(f"{where[0]}: not in the catalog: {key!r}")
            continue
    for key, entry in strings.items():
        want = arguments(key)
        for lang in LANGUAGES:
            value = translation(entry, lang)
            if value is None:
                errors.append(f"catalog: {key!r} has no {lang} translation")
            elif arguments(value) != want:
                errors.append(f"catalog: {key!r} {lang} placeholders {arguments(value)} != {want}: {value!r}")
    return errors


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    sub.add_parser("check")
    sub.add_parser("keys")
    m = sub.add_parser("missing")
    m.add_argument("-o", "--output")
    a = sub.add_parser("apply")
    a.add_argument("files", nargs="+")
    args = ap.parse_args()

    keys, problems = extract()
    catalog = load_catalog()
    if args.cmd == "keys":
        for key, where in keys.items():
            print(f"{json.dumps(key, ensure_ascii=False)}\t{', '.join(where)}")
        for p in problems:
            print("problem: " + p, file=sys.stderr)
        return 1 if problems else 0
    if args.cmd == "missing":
        strings = catalog.get("strings", {})
        out = OrderedDict()
        for key in keys:
            entry = strings.get(key, {})
            langs = [l for l in LANGUAGES if translation(entry, l) is None
                     or arguments(translation(entry, l)) != arguments(key)]
            if langs:
                out[key] = langs
        text = json.dumps(out, ensure_ascii=False, indent=1)
        if args.output:
            Path(args.output).write_text(text + "\n", encoding="utf-8")
            print(f"{len(out)} texts need translations -> {args.output}")
        else:
            print(text)
        return 0
    if args.cmd == "apply":
        strings = catalog.setdefault("strings", {})
        for key in keys:
            strings.setdefault(key, {"localizations": {}})
        stale = [k for k in strings if k not in keys]
        for k in stale:
            del strings[k]
        applied = 0
        for f in args.files:
            data = json.loads(Path(f).read_text(encoding="utf-8"))
            for lang, entries in data.items():
                if lang not in LANGUAGES:
                    raise SystemExit(f"{f}: unknown language {lang}")
                for key, value in entries.items():
                    if key not in strings:
                        continue
                    if arguments(value) != arguments(key):
                        print(f"skipped {lang} {key!r}: placeholders differ: {value!r}", file=sys.stderr)
                        continue
                    strings[key].setdefault("localizations", {})[lang] = {
                        "stringUnit": {"state": "translated", "value": value}}
                    applied += 1
        save_catalog(catalog)
        print(f"{len(strings)} keys, {applied} translations applied, {len(stale)} stale keys dropped")
        return 0
    # check
    errors = problems + check_catalog(catalog, keys)
    stale = [k for k in catalog.get("strings", {}) if k not in keys]
    for k in stale:
        errors.append(f"catalog: {k!r} is used by no source (run apply to drop it)")
    for e in errors:
        print(e)
    print(f"{len(keys)} texts, {len(catalog.get('strings', {}))} catalog keys, {len(errors)} problems")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
