#!/usr/bin/env python3
"""Check the emitted encryption declaration in a Miradita macOS archive."""

import argparse
from pathlib import Path
import plistlib
from xml.parsers.expat import ExpatError


def read_plist(path):
    with path.open("rb") as file:
        data = plistlib.load(file)
    if not isinstance(data, dict):
        raise ValueError("Expected a plist dictionary")
    return data


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    archive = parser.parse_args().archive
    try:
        root = archive.resolve()
        metadata = read_plist(archive / "Info.plist")
        app = (archive / "Products" / metadata["ApplicationProperties"]["ApplicationPath"]).resolve()
        if not app.is_relative_to(root):
            raise ValueError("Archive metadata points outside the archive")
        info = read_plist(app / "Contents" / "Info.plist")
    except (OSError, ValueError, TypeError, KeyError, ExpatError, plistlib.InvalidFileException) as error:
        parser.exit(1, f"Cannot read macOS archive metadata: {error}\n")

    if info.get("CFBundleSupportedPlatforms") != ["MacOSX"]:
        parser.exit(1, "Expected a macOS app in the archive.\n")
    if info.get("ITSAppUsesNonExemptEncryption") is not False:
        parser.exit(1, "Expected ITSAppUsesNonExemptEncryption to be the Boolean false.\n")
    print("Verified macOS archive encryption declaration.")


if __name__ == "__main__":
    main()
