#!/usr/bin/env python3
"""Validate Miradita App Store Connect config, AppIcon catalogs, and ExportOptions plist."""
from __future__ import annotations

import json
import plistlib
import re
import struct
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PNG_SIGNATURE = b"\x89PNG\r\n\x1a\n"
ICONSETS = (
    "App/Assets.xcassets/PerchMobile.appiconset",
    "App/Assets.xcassets/PerchMac.appiconset",
    "WatchApp/Assets.xcassets/PerchWatch.appiconset",
)


def png_info(path: Path) -> tuple[int, int, int]:
    """Return (width, height, color_type) from a PNG IHDR chunk without external dependencies."""
    data = path.read_bytes()
    if len(data) < 26 or data[:8] != PNG_SIGNATURE or data[12:16] != b"IHDR" or struct.unpack(">I", data[8:12])[0] != 13:
        raise ValueError(f"Not a valid PNG file: {path}")
    width, height, _bit_depth, color_type = struct.unpack(">IIBB", data[16:26])
    return width, height, color_type


def validate_asc_submit(root: Path) -> list[str]:
    problems: list[str] = []
    asc_path = root / ".github/asc-submit.json"
    if not asc_path.is_file():
        return ["Missing .github/asc-submit.json"]
    try:
        asc = json.loads(asc_path.read_text(encoding="utf-8"))
    except ValueError as err:
        return [f"Invalid JSON in .github/asc-submit.json: {err}"]
    if not isinstance(asc, dict):
        return [f".github/asc-submit.json: expected a JSON object, got {type(asc).__name__}"]

    raw_bundle_id = asc.get("bundle_id")
    if not isinstance(raw_bundle_id, str) or not raw_bundle_id.strip():
        problems.append("asc-submit.json: missing bundle_id")
        bundle_id = ""
    else:
        bundle_id = raw_bundle_id.strip()
    project_yml = root / "project.yml"
    if bundle_id and project_yml.is_file() and f"PRODUCT_BUNDLE_IDENTIFIER: {bundle_id}" not in project_yml.read_text(encoding="utf-8"):
        problems.append(f"asc-submit.json: bundle_id {bundle_id!r} not found in project.yml")

    raw_metadata_doc = asc.get("metadata_doc")
    if raw_metadata_doc is not None:
        if not isinstance(raw_metadata_doc, str) or not raw_metadata_doc.strip():
            problems.append(f"asc-submit.json: metadata_doc must be a non-empty string, got {raw_metadata_doc!r}")
        elif not (root / raw_metadata_doc.strip()).is_file():
            problems.append(f"asc-submit.json: metadata_doc not found: {raw_metadata_doc.strip()}")

    platforms = asc.get("platforms")
    if platforms is None:
        problems.append("asc-submit.json: missing platforms")
    elif not isinstance(platforms, dict):
        problems.append(f"asc-submit.json: 'platforms' must be an object, got {type(platforms).__name__}")
    else:
        for platform in ("ios", "macos", "tvos"):
            if platform not in platforms:
                problems.append(f"asc-submit.json: missing platform {platform!r}")
            elif not isinstance(platforms[platform], dict):
                problems.append(
                    f"asc-submit.json: platform {platform!r} must be an object, got {type(platforms[platform]).__name__}"
                )

    return problems


def validate_app_icons(root: Path) -> list[str]:
    problems: list[str] = []
    for rel_iconset in ICONSETS:
        iconset = root / rel_iconset
        contents_path = iconset / "Contents.json"
        if not contents_path.is_file():
            problems.append(f"Missing {rel_iconset}/Contents.json")
            continue
        try:
            contents = json.loads(contents_path.read_text(encoding="utf-8"))
        except ValueError as err:
            problems.append(f"Invalid JSON in {rel_iconset}/Contents.json: {err}")
            continue

        if not isinstance(contents, dict):
            problems.append(f"{rel_iconset}/Contents.json: expected a JSON object, got {type(contents).__name__}")
            continue

        images = contents.get("images")
        if images is None:
            problems.append(f"{rel_iconset}/Contents.json has no image entries")
            continue
        if not isinstance(images, list):
            problems.append(f"{rel_iconset}/Contents.json: 'images' must be a list, got {type(images).__name__}")
            continue
        if not images:
            problems.append(f"{rel_iconset}/Contents.json has no image entries")
            continue

        referenced: set[str] = set()
        for entry in images:
            if not isinstance(entry, dict):
                problems.append(f"{rel_iconset}: image entry must be a JSON object, got {type(entry).__name__}: {entry!r}")
                continue
            filename = entry.get("filename")
            if not isinstance(filename, str) or not filename.strip():
                problems.append(f"{rel_iconset}: entry missing filename or filename is not a string: {entry!r}")
                continue
            referenced.add(filename)
            png_path = iconset / filename
            if not png_path.is_file():
                problems.append(f"{rel_iconset}: missing file {filename}")
                continue

            match = re.fullmatch(r"(\d+)x(\d+)", str(entry.get("size") or ""))
            scale_match = re.fullmatch(r"([1-9]\d*)x", str(entry.get("scale") or "1x"))
            if not match or not scale_match:
                problems.append(f"{rel_iconset}/{filename}: invalid size/scale {entry.get('size')} @ {entry.get('scale')}")
                continue

            scale = int(scale_match.group(1))
            expected = (int(match.group(1)) * scale, int(match.group(2)) * scale)
            try:
                width, height, color_type = png_info(png_path)
            except ValueError as err:
                problems.append(str(err))
                continue

            if (width, height) != expected:
                problems.append(f"{rel_iconset}/{filename}: dimensions {(width, height)} do not match expected {expected}")

            plat = entry.get("platform") or entry.get("idiom")
            if plat in ("ios", "watchos") and color_type in (4, 6):
                problems.append(
                    f"{rel_iconset}/{filename}: iOS/watchOS icon must be opaque (no alpha channel), got PNG color_type={color_type}"
                )

        for png in sorted(iconset.glob("*.png")):
            if png.name not in referenced:
                problems.append(f"{rel_iconset}: unreferenced PNG file {png.name}")

    return problems


def validate_export_options(root: Path) -> list[str]:
    export_plist = root / "App/ExportOptions-AppStore.plist"
    if not export_plist.is_file():
        return ["Missing App/ExportOptions-AppStore.plist"]
    try:
        plist = plistlib.loads(export_plist.read_bytes())
    except Exception as err:  # noqa: BLE001
        return [f"Invalid plist in App/ExportOptions-AppStore.plist: {err}"]
    if not isinstance(plist, dict):
        return [f"App/ExportOptions-AppStore.plist: expected dictionary root, got {type(plist).__name__}"]
    if plist.get("method") != "app-store-connect":
        return [f"App/ExportOptions-AppStore.plist: expected method 'app-store-connect', got {plist.get('method')!r}"]
    return []


def validate_all(root: Path = ROOT) -> list[str]:
    return validate_asc_submit(root) + validate_app_icons(root) + validate_export_options(root)


def main() -> int:
    problems = validate_all(ROOT)
    if problems:
        for problem in problems:
            print(f"ERROR: {problem}", file=sys.stderr)
        return 1
    print("OK: Miradita ASC config, AppIcon catalogs, and ExportOptions-AppStore.plist are valid.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
