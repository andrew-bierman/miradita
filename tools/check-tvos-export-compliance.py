#!/usr/bin/env python3
"""Check the generated tvOS export-compliance declaration before a release build.

This is intentionally source-only: XcodeGen consumes project.yml and emits the
target Info.plist. The tvOS target uses only Apple's exempt platform crypto
(URLSession TLS, Keychain, CryptoKit hashing), so the declaration must remain
the Boolean false for that target only.
"""
from __future__ import annotations

from pathlib import Path
import re
import sys

PROJECT = Path(__file__).resolve().parents[1] / "project.yml"
TARGET_RE = re.compile(r"^  ([A-Za-z0-9]+):\n(?=    (?:type|platform|sources|settings|info):)", re.MULTILINE)

def target_blocks(text: str) -> dict[str, str]:
    starts = list(TARGET_RE.finditer(text))
    blocks: dict[str, str] = {}
    for i, match in enumerate(starts):
        end = starts[i + 1].start() if i + 1 < len(starts) else len(text)
        blocks[match.group(1)] = text[match.start():end]
    return blocks

def main() -> int:
    text = PROJECT.read_text(encoding="utf-8")
    blocks = target_blocks(text)
    tv = blocks.get("BeszelTV")
    if tv is None:
        print("missing BeszelTV target", file=sys.stderr)
        return 1
    expected = "        ITSAppUsesNonExemptEncryption: false"
    if expected not in tv:
        print("BeszelTV must declare ITSAppUsesNonExemptEncryption: false", file=sys.stderr)
        return 1
    if "ITSAppUsesNonExemptEncryption:" in tv and tv.count("ITSAppUsesNonExemptEncryption:") != 1:
        print("BeszelTV declaration must appear exactly once", file=sys.stderr)
        return 1
    for name, block in blocks.items():
        if name != "BeszelTV" and "ITSAppUsesNonExemptEncryption:" in block:
            print(f"unexpected export declaration in {name}", file=sys.stderr)
            return 1
    print("tvOS export-compliance declaration is present and target-scoped")
    return 0

if __name__ == "__main__":
    raise SystemExit(main())
