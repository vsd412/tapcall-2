"""Exercise enrollment, resuming and file integrity with tiny synthetic archives."""
import hashlib
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
from zipfile import ZipFile

import install_library as installer


class InstallerTests(unittest.TestCase):
    def setUp(self):
        workspace = tempfile.TemporaryDirectory()
        self.addCleanup(workspace.cleanup)
        self.local = Path(workspace.name).resolve()
        self.home = self.local/'new user'
        self.home.mkdir()
        self.clip = 'clips/fall-03-cam0.mp4'
        self.target = self.home/self.clip
        self.archive = self.local/'sample.zip'
        self.payload = b'test clip'
        self.files = {self.clip: [len(self.payload), hashlib.sha256(self.payload).hexdigest()]}
        self.pack()

    def pack(self, extra=None):
        with ZipFile(self.archive, 'w') as z:
            z.writestr('DATASETS.txt', b'credits')
            z.writestr(self.clip, self.payload)
            if extra:
                z.writestr(extra, b'unexpected')
        self.record = dict(size=self.archive.stat().st_size, sha256=installer.checksum(self.archive),
                           files=self.files)

    def apply(self):
        remaining = installer.missing_files(self.home, self.record)
        installer.install_pack(self.home, self.archive.name, self.record, remaining, self.local)

    def test_verified_local_archive_and_repeat_do_not_need_network(self):
        with patch.object(installer, 'fetch', side_effect=AssertionError('network')):
            self.apply()
            original = self.target.stat().st_mtime_ns
            self.archive.unlink()
            self.apply()
            self.assertEqual(self.target.read_bytes(), self.payload)
            self.assertEqual(self.target.stat().st_mtime_ns, original)

    def test_retry_after_an_interrupted_download_and_keep_user_files(self):
        data = self.archive.read_bytes()
        self.archive.unlink()
        stars = self.home/'stars.json'
        stars.write_bytes(b'unchanged')

        def download(url, path, *args):
            self.assertEqual(url, installer.RELEASE+'sample.zip')
            path.write_bytes(data)
            installer.verify(path, *args)

        with patch.object(installer, 'fetch', side_effect=OSError('interrupted')):
            with self.assertRaises(OSError):
                self.apply()
        self.assertFalse(self.target.exists())
        with patch.object(installer, 'fetch', side_effect=download):
            self.apply()
        self.assertEqual(stars.read_bytes(), b'unchanged')
        self.assertEqual(self.target.read_bytes(), self.payload)

    def test_tampered_pack_or_file_cannot_install(self):
        data = self.archive.read_bytes()
        self.archive.write_bytes(bytes(len(data)))
        with self.assertRaises(ValueError):
            self.apply()
        self.archive.write_bytes(data)
        self.files[self.clip][1] = '0'*64
        with self.assertRaises(ValueError):
            self.apply()
        self.assertFalse(self.target.exists())

    def test_existing_video_and_model_never_replaced(self):
        self.target.parent.mkdir()
        self.target.write_bytes(b'personal')
        old_model = self.home/'yolov8n-pose.pt'
        old_model.write_bytes(b'custom')
        with self.assertRaises(ValueError):
            self.apply()
        with self.assertRaises(ValueError):
            installer.ensure_pose(self.home)
        self.assertEqual(old_model.read_bytes(), b'custom')
        self.assertEqual(self.target.read_bytes(), b'personal')

    def test_reject_unexpected_member_and_paths_outside_the_library(self):
        for name in ('/private', '../other', 'a/../../other', 'D:/other', 'a\\b', 'a/./b'):
            with self.assertRaises(ValueError):
                installer.destination(self.home, name)
        self.pack('../unsafe')
        with self.assertRaises(ValueError):
            self.apply()
        self.assertFalse((self.local/'unsafe').exists())
        self.assertFalse(self.target.exists())

    def test_catalog_covers_the_two_complete_sets_and_only_data(self):
        catalog = json.loads((installer.ROOT/'library-packs.json').read_text())
        self.assertEqual(len(catalog), 5)
        names = {name for pack in catalog.values() for name in pack['files']}
        self.assertEqual(sum(n.endswith('cam0.mp4') for n in names), 70)
        self.assertEqual(sum(n.startswith('external/') and n.endswith('.mp4') for n in names), 150)
        self.assertEqual(sum(n.endswith('data.csv') for n in names), 70)
        self.assertEqual(sum(n.startswith('library/') and n.endswith('.json') for n in names), 220)
        self.assertEqual(sum(n.endswith('.jpg') for n in names), 220)
        self.assertEqual(len(names), 733)
        self.assertIn('temporal/shadow.json', names)
        self.assertIn('external/LICENSE', names)
        self.assertIn('external/README.md', names)
        for name in names:
            installer.destination(self.home, name)
