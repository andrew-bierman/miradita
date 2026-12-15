"""Compare a tvOS archive with an operator-selected release candidate."""
import argparse
from pathlib import Path
import plistlib
from xml.parsers.expat import ExpatError


def read_plist(path, root):
    if not path.resolve().is_relative_to(root):
        raise ValueError("Archive metadata points outside the archive")
    with path.open("rb") as stream:
        data = plistlib.load(stream)
    if not isinstance(data, dict):
        raise ValueError("Expected a plist dictionary")
    return data


def verify(archive, bundle, version, build, encryption):
    root = archive.resolve()
    props = read_plist(root / "Info.plist", root)["ApplicationProperties"]
    path = Path(props["ApplicationPath"])
    if path.parent != Path("Applications") or path.suffix != ".app":
        raise ValueError("Expected an application under Products/Applications")
    app = read_plist(root / "Products" / path / "Info.plist", root)
    expected = {"CFBundleIdentifier": bundle, "CFBundleShortVersionString": version,
                "CFBundleVersion": build}
    for key, value in expected.items():
        if not value or props.get(key) != value or app.get(key) != value:
            raise ValueError(f"Archive and app must match the selected {key}")
    if app.get("CFBundleSupportedPlatforms") != ["AppleTVOS"]:
        raise ValueError("Expected a physical tvOS build")
    if app.get("ITSAppUsesNonExemptEncryption") is not encryption:
        raise ValueError("Expected the selected Boolean encryption declaration")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    for flag in ("bundle", "version", "build"):
        parser.add_argument("--" + flag, required=True)
    parser.add_argument("--encryption", required=True, choices=("true", "false"))
    args = parser.parse_args()
    try:
        verify(args.archive, args.bundle, args.version, args.build, args.encryption == "true")
    except (OSError, ValueError, KeyError, TypeError, ExpatError, plistlib.InvalidFileException) as error:
        parser.exit(1, f"Cannot verify tvOS archive: {error}\n")
    print("Verified tvOS archive identity and encryption metadata.")
