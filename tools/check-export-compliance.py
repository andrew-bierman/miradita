#!/usr/bin/env python3
"""Check an app plist declares Boolean false, not a string or integer."""

import argparse
import plistlib
import sys
from pathlib import Path
from xml.parsers.expat import ExpatError

KEY = "ITSAppUsesNonExemptEncryption"


def check(data):
    if not isinstance(data, dict) or data.get(KEY) is not False:
        raise ValueError(f"{KEY} must be present and Boolean false")


def self_test():
    fixtures = [({}, False), ({KEY: True}, False), ({KEY: "false"}, False),
                ({KEY: 0}, False), ({KEY: False}, True)]
    for fmt in (plistlib.FMT_XML, plistlib.FMT_BINARY):
        for data, expected in fixtures:
            try:
                check(plistlib.loads(plistlib.dumps(data, fmt=fmt)))
            except ValueError:
                passed = False
            else:
                passed = True
            if passed != expected:
                raise ValueError(f"fixture {data!r} ({fmt.name}) did not behave as expected")
    print("Export-compliance fixtures passed (XML and binary)")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("plist", type=Path, nargs="?")
    group.add_argument("--self-test", action="store_true")
    args = parser.parse_args()
    try:
        if args.self_test:
            self_test()
        else:
            with args.plist.open("rb") as stream:
                check(plistlib.load(stream))
            print(f"{args.plist}: {KEY} is Boolean false")
    except (OSError, ValueError, ExpatError, plistlib.InvalidFileException) as error:
        print(error, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
