"""Behavior checks for the reproducible artwork pipeline; no application runtime tests."""
import copy
import hashlib
import json
from pathlib import Path
import sys
import tempfile
import unittest
import xml.etree.ElementTree as ET

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import generate_brand_assets as branding
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
SCRATCH = ROOT / '.build/BrandingAssets/tests'
APPROVED_SHA256 = '70a1a7d794142e30bb456071d91c0a0553917cf214c784ab886c977ac6713f23'


def file_bytes(root):
    return {str(path.relative_to(root)): path.read_bytes() for path in root.rglob('*') if path.is_file()}


class BrandAssetTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.manifest = branding.load_manifest()
        cls.master = ROOT / cls.manifest['source']
        SCRATCH.mkdir(parents=True, exist_ok=True)

    def scratch(self):
        temporary = tempfile.TemporaryDirectory(dir=SCRATCH)
        self.addCleanup(temporary.cleanup)
        return Path(temporary.name)

    def small_manifest(self):
        manifest = copy.deepcopy(self.manifest)
        manifest['catalogs'] = [{
            'path': 'Sample.appiconset', 'kind': 'appiconset',
            'images': [{'filename': 'Icon.png', 'idiom': 'universal', 'size': '64x64',
                        'composition': 'square'}],
        }]
        return manifest

    def test_master_and_selected_layers_keep_resolvable_fragments(self):
        self.assertEqual(hashlib.sha256(self.master.read_bytes()).hexdigest(), APPROVED_SHA256)
        for group in ('background', 'dashboard-m', 'canary-bird'):
            with self.subTest(group=group):
                document = branding.composed_svg(self.master, self.manifest['compositions']['tv'], (400, 240), [group])
                self.assertFalse(branding.missing_fragments(ET.fromstring(document)))
                image = branding.render_image(document, opaque=group == 'background')
                self.assertEqual(image.size, (400, 240))
                if group != 'background':
                    alpha = image.getchannel('A')
                    self.assertEqual(alpha.getextrema(), (0, 255))
                    self.assertIsNotNone(alpha.getbbox())
        # The cream breast depends on the SVG use/clipPath fragment, not a copied drawing.
        bird = branding.render_image(branding.composed_svg(self.master, self.manifest['compositions']['square'], (1254, 1254), ['canary-bird']), opaque=False)
        self.assertGreater(bird.getpixel((520, 435))[0], 230)
        self.assertLess(bird.getpixel((520, 435))[2], 250)
        self.assertEqual(bird.getpixel((460, 500))[3], 0)
        # The master reuses id=wing for a gradient and a path. The rendered wing
        # must retain its olive gradient instead of silently losing that path.
        wing = bird.getpixel((720, 400))
        self.assertTrue(130 < wing[0] < 210 and 100 < wing[1] < 180 and wing[2] < 70, wing)

    def test_two_generations_match_bytes_and_preserve_master(self):
        before = self.master.read_bytes()
        first, second = self.scratch(), self.scratch()
        manifest = self.small_manifest()
        branding.generate(manifest, first)
        branding.generate(manifest, second)
        self.assertEqual(file_bytes(first), file_bytes(second))
        self.assertEqual(self.master.read_bytes(), before)
        self.assertEqual(branding.check(manifest, first, self.scratch()), [])

    def test_check_reports_changed_and_missing_paths_without_rewriting(self):
        manifest, output = self.small_manifest(), self.scratch()
        branding.generate(manifest, output)
        image = output / 'Sample.appiconset/Icon.png'
        image.write_bytes(b'changed artwork')
        contents = output / 'Sample.appiconset/Contents.json'
        contents.unlink()
        before = file_bytes(output)
        differences = branding.check(manifest, output, self.scratch())
        self.assertTrue(any('Sample.appiconset/Icon.png' in difference for difference in differences))
        self.assertTrue(any('Sample.appiconset/Contents.json' in difference for difference in differences))
        self.assertEqual(file_bytes(output), before)

    def test_catalog_validation_checks_dimensions_alpha_and_references(self):
        manifest, output = self.small_manifest(), self.scratch()
        branding.generate(manifest, output)
        self.assertEqual(branding.validate(manifest, output), [])
        image = output / 'Sample.appiconset/Icon.png'
        Image.new('RGBA', (32, 64), (0, 0, 0, 0)).save(image)
        problems = branding.validate(manifest, output)
        self.assertTrue(any('dimensions' in problem for problem in problems))
        self.assertTrue(any('opaque' in problem for problem in problems))
        contents = output / 'Sample.appiconset/Contents.json'
        value = json.loads(contents.read_text())
        value['images'][0]['filename'] = 'Missing.png'
        contents.write_text(json.dumps(value))
        self.assertTrue(any('Missing.png' in problem for problem in branding.validate(manifest, output)))

    def test_platform_compositions_preserve_uniform_scale_and_alpha_contracts(self):
        for composition, opaque in [('tv', True), ('square', True), ('watch', True), ('vision', True), ('mac', False)]:
            with self.subTest(composition=composition):
                image = branding.render_image(branding.composed_svg(self.master, self.manifest['compositions'][composition], (128, 128)), opaque)
                self.assertEqual(image.mode, 'RGB' if opaque else 'RGBA')
                if composition == 'mac':
                    self.assertEqual(image.getpixel((0, 0))[3], 0)
                    self.assertEqual(image.getpixel((64, 64))[3], 255)
        root = ET.fromstring(branding.composed_svg(self.master, self.manifest['compositions']['tv'], (400, 240)))
        transform = next(element.attrib['transform'] for element in root if 'transform' in element.attrib)
        self.assertRegex(transform, r'scale\([0-9.]+\)$')


if __name__ == '__main__':
    unittest.main()
