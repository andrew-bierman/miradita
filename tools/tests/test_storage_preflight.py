import sys
from pathlib import Path
import tempfile
import unittest
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from storage_preflight import require_external_path, require_free_space, GIB
from build import output_paths

class StoragePreflightTests(unittest.TestCase):
    def test_rejects_low_space_on_either_volume(self):
        for internal, external in [(14, 100), (100, 29)]:
            with self.assertRaises(ValueError): require_free_space(internal * GIB, external * GIB)
        require_free_space(15 * GIB, 30 * GIB)

    def test_resolves_symlinks_before_allowing_output(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp) / 'external'; root.mkdir()
            outside = Path(temp) / 'internal'; outside.mkdir()
            (root / 'escape').symlink_to(outside, target_is_directory=True)
            self.assertEqual(require_external_path(root / 'new', root), (root / 'new').resolve())
            with self.assertRaises(ValueError): require_external_path(root / 'escape/result', root)
            with self.assertRaises(ValueError): require_external_path(outside, root)

    def test_archives_and_exports_require_explicit_destinations(self):
        for command in [['xcodebuild', 'archive', '-derivedDataPath', '/ssd/build'], ['xcodebuild', '-exportArchive', '-archivePath', '/ssd/app.xcarchive']]:
            with self.assertRaises(ValueError): output_paths(command)
        self.assertEqual(output_paths(['xcodebuild', '-exportArchive', '-archivePath', '/ssd/app.xcarchive', '-exportPath', '/ssd/export']), ['/ssd/app.xcarchive', '/ssd/export'])

    def test_test_commands_require_explicit_results_and_build_roots(self):
        for command in [['xcodebuild', 'build'], ['xcodebuild', 'test', '-derivedDataPath', '/ssd/build'], ['swift', 'test', '--scratch-path', '/ssd/build']]:
            with self.assertRaises(ValueError): output_paths(command)
        self.assertEqual(output_paths(['xcodebuild', 'test-without-building', '-xctestrun', '/ssd/test.xctestrun', '-resultBundlePath', '/ssd/result']), ['/ssd/result', '/ssd/test.xctestrun'])

if __name__ == '__main__': unittest.main()
