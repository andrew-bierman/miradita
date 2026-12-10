#!/usr/bin/env python3
"""Check the emitted encryption declaration in a Miradita macOS archive."""

import argparse
from pathlib import Path
import plistlib


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    archive = parser.parse_args().archive
    try:
        with (archive / "Info.plist").open("rb") as file:
            metadata = plistlib.load(file)
        app = archive / "Products" / metadata["ApplicationProperties"]["ApplicationPath"]
        with (app / "Contents" / "Info.plist").open("rb") as file:
            info = plistlib.load(file)
    except (OSError, ValueError, TypeError, KeyError, plistlib.InvalidFileException) as error:
        parser.exit(1, f"Cannot read macOS archive metadata: {error}\n")

    if info.get("CFBundleSupportedPlatforms") != ["MacOSX"]:
        parser.exit(1, "Expected a macOS app in the archive.\n")
    if info.get("ITSAppUsesNonExemptEncryption") is not False:
        parser.exit(1, "Expected ITSAppUsesNonExemptEncryption to be the Boolean false.\n")
    print("Verified macOS archive encryption declaration.")


if __name__ == "__main__":
    main()
