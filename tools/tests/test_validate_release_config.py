"""Unit tests for tools/validate_release_config.py."""
from __future__ import annotations

import json
import plistlib
import struct
import sys
import tempfile
import unittest
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools"))
import validate_release_config as validator  # noqa: E402


def make_png(width: int, height: int, color_type: int) -> bytes:
    ihdr = struct.pack(">IIBBBBB", width, height, 8, color_type, 0, 0, 0)
    ihdr_chunk = (
        struct.pack(">I", len(ihdr))
        + b"IHDR"
        + ihdr
        + struct.pack(">I", zlib.crc32(b"IHDR" + ihdr) & 0xFFFFFFFF)
    )
    iend_chunk = struct.pack(">I", 0) + b"IEND" + struct.pack(">I", zlib.crc32(b"IEND") & 0xFFFFFFFF)
    return b"\x89PNG\r\n\x1a\n" + ihdr_chunk + iend_chunk


def write_valid_iconsets(root: Path) -> None:
    for rel in validator.ICONSETS:
        iconset = root / rel
        iconset.mkdir(parents=True)
        (iconset / "Icon.png").write_bytes(make_png(1024, 1024, color_type=2))
        contents = {
            "images": [
                {
                    "filename": "Icon.png",
                    "idiom": "universal",
                    "platform": "ios",
                    "size": "1024x1024",
                }
            ],
            "info": {"author": "xcode", "version": 1},
        }
        (iconset / "Contents.json").write_text(json.dumps(contents), encoding="utf-8")


class ValidateReleaseConfigTests(unittest.TestCase):
    def test_repo_passes_validation(self) -> None:
        self.assertEqual(validator.validate_all(ROOT), [])

    def test_malformed_asc_submit_shapes_caught_without_tracebacks(self) -> None:
        cases = [
            ([1, 2], "expected a JSON object"),
            ("not-an-object", "expected a JSON object"),
            (42, "expected a JSON object"),
            ({"platforms": "ios"}, "'platforms' must be an object"),
            ({"platforms": ["ios", "macos", "tvos"]}, "'platforms' must be an object"),
            ({"platforms": None}, "missing platforms"),
            ({"platforms": {"ios": {}, "macos": {}, "tvos": {}}}, "missing bundle_id"),
            ({"bundle_id": 123, "platforms": {"ios": {}, "macos": {}, "tvos": {}}}, "missing bundle_id"),
            ({"bundle_id": "  ", "platforms": {"ios": {}, "macos": {}, "tvos": {}}}, "missing bundle_id"),
            (
                {"bundle_id": "com.example.app", "metadata_doc": 123, "platforms": {"ios": {}, "macos": {}, "tvos": {}}},
                "metadata_doc must be a non-empty string",
            ),
            (
                {"bundle_id": "com.example.app", "platforms": {"ios": "yes", "macos": {}, "tvos": {}}},
                "platform 'ios' must be an object",
            ),
        ]
        for payload, expected in cases:
            with self.subTest(payload=payload):
                with tempfile.TemporaryDirectory() as tmp:
                    root = Path(tmp)
                    (root / ".github").mkdir()
                    (root / ".github/asc-submit.json").write_text(json.dumps(payload), encoding="utf-8")
                    problems = validator.validate_asc_submit(root)
                    self.assertTrue(any(expected in p for p in problems), problems)

    def test_png_info_rejects_wrong_ihdr_length(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "bad.png"
            path.write_bytes(
                b"\x89PNG\r\n\x1a\n" + struct.pack(">I", 99) + b"IHDR" + struct.pack(">IIBBBBB", 10, 10, 8, 2, 0, 0, 0)
            )
            with self.assertRaises(ValueError):
                validator.png_info(path)

    def test_bundle_id_mismatch_and_missing_doc_caught(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / ".github").mkdir()
            (root / "project.yml").write_text("PRODUCT_BUNDLE_IDENTIFIER: com.example.other\n", encoding="utf-8")
            asc = {
                "bundle_id": "com.biermancollective.miradita.app",
                "metadata_doc": "docs/missing.md",
                "platforms": {"ios": {}},
            }
            (root / ".github/asc-submit.json").write_text(json.dumps(asc), encoding="utf-8")
            problems = validator.validate_asc_submit(root)
            self.assertTrue(any("not found in project.yml" in p for p in problems), problems)
            self.assertTrue(any("metadata_doc not found" in p for p in problems), problems)
            self.assertTrue(any("missing platform 'tvos'" in p for p in problems), problems)

    def test_ios_alpha_icon_and_orphan_caught(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            for rel in validator.ICONSETS:
                iconset = root / rel
                iconset.mkdir(parents=True)
                (iconset / "Icon.png").write_bytes(make_png(512, 512, color_type=6))
                (iconset / "Orphan.png").write_bytes(make_png(1024, 1024, color_type=2))
                contents = {
                    "images": [
                        {"filename": "Icon.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"}
                    ],
                    "info": {"author": "xcode", "version": 1},
                }
                (iconset / "Contents.json").write_text(json.dumps(contents), encoding="utf-8")
            problems = validator.validate_app_icons(root)
            self.assertTrue(any("dimensions (512, 512)" in p for p in problems), problems)
            self.assertTrue(any("must be opaque" in p for p in problems), problems)
            self.assertTrue(any("unreferenced PNG file Orphan.png" in p for p in problems), problems)

    def test_bad_export_plist_caught(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "App").mkdir()
            (root / "App/ExportOptions-AppStore.plist").write_bytes(plistlib.dumps({"method": "development"}))
            problems = validator.validate_export_options(root)
            self.assertTrue(any("app-store-connect" in p for p in problems), problems)

    def test_missing_export_plist_caught(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            problems = validator.validate_export_options(Path(tmp))
            self.assertEqual(problems, ["Missing App/ExportOptions-AppStore.plist"])

    def test_non_dict_export_plist_caught(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "App").mkdir()
            (root / "App/ExportOptions-AppStore.plist").write_bytes(plistlib.dumps(["not", "a", "dict"]))
            problems = validator.validate_export_options(root)
            self.assertTrue(any("expected dictionary root" in p for p in problems), problems)

    def test_malformed_catalog_shapes_caught_without_tracebacks(self) -> None:
        bad_contents = [
            ([], "expected a JSON object"),
            ({"images": {"filename": "Icon.png"}}, "'images' must be a list"),
            ({"images": ["not-an-object", 42]}, "image entry must be a JSON object"),
            ({"images": [{"size": "1024x1024"}]}, "missing filename"),
            ({"images": [{"filename": 123, "size": "1024x1024"}]}, "filename is not a string"),
            ({"images": [{"filename": ["Icon.png"], "size": "1024x1024"}]}, "filename is not a string"),
            (
                {"images": [{"filename": "Icon.png", "platform": "ios", "size": "1024x1024", "scale": "0x"}]},
                "invalid size/scale",
            ),
            (
                {"images": [{"filename": "Icon.png", "platform": "ios", "size": "1024x1024", "scale": "bad"}]},
                "invalid size/scale",
            ),
        ]
        for contents, expected in bad_contents:
            with self.subTest(contents=contents):
                with tempfile.TemporaryDirectory() as tmp:
                    root = Path(tmp)
                    write_valid_iconsets(root)
                    target = root / validator.ICONSETS[0] / "Contents.json"
                    target.write_text(json.dumps(contents), encoding="utf-8")
                    problems = validator.validate_app_icons(root)
                    self.assertTrue(any(expected in problem for problem in problems), problems)


if __name__ == "__main__":
    unittest.main()
