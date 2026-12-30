#!/usr/bin/env python3
"""Checks the rules of docs/architecture.md and docs/code-style.md that a script can decide.

Every violation fails the check. If the user agrees to postpone some, --update-baseline
writes them to scripts/structure-baseline.txt. After that a new violation still fails, and
so does a baseline line that no longer applies, which keeps the baseline shrinking.
"""

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BASELINE = ROOT / "scripts" / "structure-baseline.txt"

MAX_FILE_LINES = 400

# The modules each directory may import. Keep in sync with docs/architecture.md, section 2.
ALLOWED_IMPORTS = {
    "Sources/MMCore": {"Foundation"},
    "Sources/MMGit": {"Foundation", "CryptoKit", "MMCore"},
    "Sources/MMServer": {
        "Foundation", "CryptoKit", "MMCore", "MMGit", "Hummingbird", "HTTPTypes", "Logging",
    },
    "Sources/MMClient": {"Foundation", "Observation", "Security", "MMCore"},
    "Sources/MMHost": {"Foundation", "Observation", "MMCore", "MMServer"},
    "Sources/mm-inspect": {"Foundation", "CryptoKit", "MMCore", "MMGit"},
    "Sources/mm-serve": {"Foundation", "MMCore", "MMGit", "MMServer", "Hummingbird"},
    "Apps/Phone": {
        "Foundation", "Observation", "SwiftUI", "UIKit", "LocalAuthentication", "MMClient", "MMCore",
    },
    "Apps/Mac": {
        "Foundation", "Observation", "SwiftUI", "AppKit", "CoreImage", "ServiceManagement",
        "MMHost", "MMCore",
    },
}

# File names that say nothing about what the file holds.
BUCKET_NAMES = {
    "Models", "Types", "Utils", "Utilities", "Helpers", "Extensions", "Constants", "Common", "Misc",
}

MODIFIERS = r"(?:(?:public|package|internal|open|final|indirect|nonisolated|@\w+(?:\([^)]*\))?)\s+)*"
# Only declarations at column 0 are top-level. Private ones do not match and are allowed.
TYPE = re.compile(rf"^{MODIFIERS}(?:struct|class|enum|actor|protocol)\s+(\w+)")
EXTENSION = re.compile(rf"^{MODIFIERS}extension\s+(\w+)")
IMPORT = re.compile(r"^(?:@\w+\s+)?(?:public\s+|internal\s+|private\s+)?import\s+(?:\w+\s+)?(\w+)")
HAN = re.compile(r"[\u3400-\u9fff]")


def module_of(path):
    """Returns the checked directory a file belongs to, or None for unchecked files."""
    text = path.as_posix()
    return next((name for name in ALLOWED_IMPORTS if text.startswith(name + "/")), None)


def check(path):
    """Returns the violations of one Swift file, without line numbers so that they stay stable."""
    lines = (ROOT / path).read_text(encoding="utf-8").splitlines()
    module = module_of(path)
    stem = path.stem
    owner = stem.split("+")[0]
    found = []

    if len(lines) > MAX_FILE_LINES:
        found.append(f"file has more than {MAX_FILE_LINES} lines")
    if module is None:
        return found

    for name in sorted({m.group(1) for m in map(IMPORT.match, lines) if m}):
        if name not in ALLOWED_IMPORTS[module]:
            found.append(f"must not import {name}")

    if module.startswith("Sources/") and any(HAN.search(line) for line in lines):
        found.append("text in Sources must be English")

    if stem in BUCKET_NAMES:
        found.append("file name does not say what the file holds")

    types = [m.group(1) for m in map(TYPE.match, lines) if m]
    if len(types) > 1:
        found.append(f"more than one top-level type: {', '.join(types)}")
    elif len(types) == 1 and stem != "main" and types[0] != owner:
        found.append(f"file must be named after its type {types[0]}")

    for name in sorted({m.group(1) for m in map(EXTENSION.match, lines) if m}):
        if name not in types and name != owner:
            found.append(f"extension of {name} belongs in a file named {name}+Feature.swift")

    return found


def main():
    violations = set()
    for top in ("Sources", "Apps", "Tests"):
        for path in sorted((ROOT / top).rglob("*.swift")):
            relative = path.relative_to(ROOT)
            violations.update(f"{relative.as_posix()}: {message}" for message in check(relative))

    if "--update-baseline" in sys.argv:
        BASELINE.write_text("".join(line + "\n" for line in sorted(violations)), encoding="utf-8")
        print(f"Wrote {len(violations)} known violations to {BASELINE.relative_to(ROOT)}.")
        return 0

    known = set(BASELINE.read_text(encoding="utf-8").splitlines()) if BASELINE.exists() else set()
    for line in sorted(violations - known):
        print(line)
    for line in sorted(known - violations):
        print(f"{line}  <- fixed, remove this line from scripts/structure-baseline.txt")
    return 1 if violations != known else 0


if __name__ == "__main__":
    sys.exit(main())
