"""Test the redistributable launcher without reading the workstation's app data."""
from pathlib import Path
import plistlib
import tempfile
import unittest
from unittest.mock import patch
from zipfile import ZipFile

from build_viewer import MODULES, SETUP_FILES, package


class PackageTests(unittest.TestCase):
    @patch('build_viewer.platform.machine', return_value='arm64')
    def test_release_uses_current_user_and_contains_only_review_files(self, _):
        with tempfile.TemporaryDirectory() as tmp:
            target = Path(tmp)/'demo.zip'
            package(target)
            with self.assertRaises(FileExistsError):
                package(target)
            root = 'TapCall Review/'
            app = root+'TapCall 摔倒检测.app/Contents/'
            launcher = app+'MacOS/review'
            setup = root+'Setup.command'
            expected = {app+'Resources/'+name+'.py' for name in MODULES}
            expected.update(app+'Resources/'+name for name in SETUP_FILES)
            expected.update([root+'DATASETS.txt', app+'Resources/vision.svg', app+'Resources/vision.icns',
                             launcher, app+'Info.plist', app+'Resources/INSTALL.txt',
                             setup, root+'INSTALL.txt', root+'review-requirements.txt'])
            with ZipFile(target) as archive:
                self.assertIsNone(archive.testzip())
                self.assertEqual(set(archive.namelist()), expected)
                info = plistlib.loads(archive.read(app+'Info.plist'))
                self.assertEqual(info['CFBundleVersion'], '10')
                self.assertEqual(info['CFBundleIconFile'], 'vision.icns')
                self.assertEqual(archive.read(app+'Resources/vision.icns')[:4], b'icns')
                self.assertEqual(info['CFBundleExecutable'], 'review')
                self.assertEqual(info['LSArchitecturePriority'], ['arm64'])
                for path in [launcher, setup]:
                    self.assertTrue(archive.getinfo(path).external_attr >> 16 & 0o100)
                    self.assertIn(b'$HOME/Library/Application Support/TapCall Review', archive.read(path))
                for path in expected:
                    self.assertNotIn(b'/Users/', archive.read(path))

    def test_windows_uses_dedicated_python_and_matching_assets(self):
        with tempfile.TemporaryDirectory() as tmp:
            target = Path(tmp)/'demo.zip'
            package(target, windows=True)
            with ZipFile(target) as archive:
                root = 'TapCall Review/'
                self.assertIsNone(archive.testzip())
                for name in ('Start.cmd', 'Setup.cmd'):
                    data = archive.read(root+name)
                    self.assertIn(b'%LOCALAPPDATA%', data)
                    self.assertIn(b'\r\n', data)
                for name in ('review_app.py', *SETUP_FILES):
                    self.assertIn(root+'viewer/'+name, archive.namelist())
                self.assertFalse(any(name.endswith(('.mp4', '.pt', '.exe')) for name in archive.namelist()))
