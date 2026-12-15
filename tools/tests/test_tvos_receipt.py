import json
from pathlib import Path
import unittest

from tools.verify_tvos_receipt import validate


class ReceiptChecks(unittest.TestCase):
    def setUp(self):
        root = Path(__file__).resolve().parents[2]
        self.template = json.loads((root / "docs/release/tvos-receipt.json").read_text())

    def test_placeholder_and_private_data_are_rejected(self):
        with self.assertRaises(ValueError):
            validate(self.template)
        for invalid in [dict(email="operator@example.invalid"), dict(internalInstall="device-123"),
                        dict(observed="2026-02-30"), dict(internalLaunch="passed")]:
            with self.subTest(invalid=invalid), self.assertRaises(ValueError):
                validate(dict(self.template, build="7", **invalid))

    def test_review_states_are_independent(self):
        install = dict(self.template, build="7", internalInstall="passed", betaReview="not-required")
        validate(install)
        validate(dict(install, internalLaunch="failed", appReview="in-review", manualRelease="held"))
        for incomplete in [dict(appReview="approved"), dict(internalLaunch="passed")]:
            with self.assertRaises(ValueError):
                validate(dict(install, manualRelease="released", **incomplete))
        validate(dict(install, internalLaunch="passed", appReview="approved", manualRelease="released"))
