import struct
import unittest
import zlib

from capture_ipad import screenshot_size, select_screenshot, verify_test


def png_header(width, height):
    chunk = b"IHDR" + struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    return b"\x89PNG\r\n\x1a\n" + struct.pack(">I", 13) + chunk + struct.pack(">I", zlib.crc32(chunk))


def fixture(name="release-mobile-synthetic-demo_0_id.png", exported="native.png"):
    return [{"testIdentifier": "MiraditaCleanMobileReleaseUITests/testAccountFreeDemoAndReturn()",
             "attachments": [{"suggestedHumanReadableName": name, "exportedFileName": exported}]}]


class CaptureGuards(unittest.TestCase):
    def test_native_sizes(self):
        for size in ((2064, 2752), (2048, 2732), (2752, 2064), (2732, 2048)):
            self.assertEqual(screenshot_size(png_header(*size)), size)

    def test_rejects_smaller_preview_and_damaged_png(self):
        for data in (png_header(1668, 2420), png_header(2064, 2752)[:-1], b"unauthentic",
                     png_header(2064, 2752)[:-1] + b"\x00"):
            with self.assertRaises(ValueError):
                screenshot_size(data)

    def test_requires_one_successful_test(self):
        summary = {"totalTestCount": 1, "passedTests": 1, "failedTests": 0, "skippedTests": 0}
        verify_test(summary)
        for change in ({"passedTests": 0, "skippedTests": 1}, {"failedTests": 1}, {"totalTestCount": 2}):
            with self.assertRaises(ValueError):
                verify_test(summary | change)

    def test_selects_from_exact_fixture_only(self):
        self.assertEqual(select_screenshot(fixture()), "native.png")
        wrong_test = fixture()
        wrong_test[0]["testIdentifier"] = "Other/testDifferent()"
        for entries in (wrong_test, fixture("release-mobile-synthetic-host-history_0_id.png"),
                        fixture(exported="../native.png"), fixture() + fixture()):
            with self.assertRaises(ValueError):
                select_screenshot(entries)


if __name__ == "__main__":
    unittest.main()
