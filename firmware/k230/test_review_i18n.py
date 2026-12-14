"""Coverage for all three offline locales, including changes during a rotation."""
import ast
import os
from pathlib import Path
import re
from string import Formatter
import tempfile
import unittest
from unittest.mock import patch

from review_i18n import DEFAULT, LANGUAGES, MESSAGES, clip_title, error_text, preference, set_language
from video_library import Example
from video_review import Clip, Frame

os.environ.setdefault('QT_QPA_PLATFORM', 'offscreen')
try:
    from review_app import QApplication, Viewer, Worker
    from review_widgets import Gallery
except ModuleNotFoundError as exc:
    if exc.name != 'PySide6':
        raise
    QApplication = None


class TranslationTests(unittest.TestCase):
    def setUp(self):
        self.addCleanup(set_language, DEFAULT)
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.home = Path(folder.name)

    def test_translation_coverage_and_fields(self):
        def fields(text):
            return sorted((name, spec) for _, name, spec, _ in Formatter().parse(text) if name is not None)
        for source, pair in MESSAGES.items():
            self.assertEqual(len(pair), 2)
            for translation in pair:
                self.assertTrue(translation.strip())
                self.assertEqual(fields(source), fields(translation), source)
            self.assertNotRegex(pair[1], '[一-龥]')
        for module in ('review_app', 'review_network', 'review_widgets', 'video_review', 'script_review'):
            code = Path(__file__).with_name(module+'.py').read_text()
            for node in ast.walk(ast.parse(code)):
                if isinstance(node, ast.Constant) and isinstance(node.value, str):
                    if re.search('[一-龥]', node.value) and not node.value.startswith('Language /'):
                        self.assertIn(node.value, MESSAGES, (module, node.lineno))

    def test_invalid_preferences_and_verbatim_personal_filenames(self):
        pref = self.home/'language.txt'
        for value in (b'unsupported', b'\xff'):
            pref.write_bytes(value)
            self.assertEqual(preference(self.home), DEFAULT)
        clip = Example('local-x', self.home/'摔倒 {0}.mp4', '本机视频', False, '')
        for code in LANGUAGES:
            set_language(code, self.home)
            self.assertEqual(preference(self.home), code)
            self.assertEqual(clip_title(clip), clip.path.name)
        set_language('en')
        self.assertEqual(error_text('TypeError detect 必须返回 True 或 False。'),
                         'TypeError detect must return True or False.')
        self.assertEqual(error_text('example {0}'), 'example {0}')

    @unittest.skipUnless(QApplication, 'Install desktop dependencies')
    def test_switch_and_relaunch_preserve_demo_and_stars(self):
        app = QApplication.instance() or QApplication([])
        (self.home/'clips').mkdir()
        path = self.home/'clips/fall-03-cam0.mp4'
        path.touch()
        view = Viewer(self.home)
        self.addCleanup(view.close)
        entry, = view.library
        view.entry, view.queue = entry, [entry]
        view.demo_active = True
        clip = view.stage.clip = Clip(path, None)
        for i in range(3):
            frame = Frame(i, 500*i, 'EMPTY', [], False, 'EDGE' if i == 1 else '', 0)
            if i == 2:
                frame.landing, frame.landing_ms = 'OCCLUDED', 480
            clip.append(frame, memoryview(b''))
        with patch.object(Worker, 'start') as start:
            view.present()
            view.buffered()
            view.set_view(1)
            view.seek(500)
            view.toggle_star()
            for code, verdict in [('zh-Hant', '疑似摔倒'), ('en', 'Possible fall')]:
                view.language_menu.setCurrentIndex(view.language_menu.findData(code))
                self.assertEqual(view.verdict.text(), verdict)
                self.assertIs(view.stage.clip, clip)
                self.assertEqual(view.strip.limit, 500)
                self.assertTrue(view.demo_active)
                self.assertEqual(view.timeline.marks, [(500, 'EDGE')])
                self.assertTrue(view.star.starred)
                self.assertEqual(view.stage.index, 1)
                self.assertFalse(view.network.isHidden())
            self.assertEqual(start.call_count, 1)
        self.assertIn('lower edge', view.items.item(0).text())
        self.assertEqual(view.network.legend.text(), 'Read the graph')
        view.stop_demo()
        view.close()
        again = Viewer(self.home)
        self.addCleanup(again.close)
        self.assertEqual(again.language_menu.currentText(), 'English')
        gallery = Gallery(again, self.home, again.library)
        gallery.group.setCurrentText('Starred')
        self.assertEqual(gallery.visible, [entry])
        self.assertIn('Fall 03', gallery.listing.item(0).text())
        gallery.close()
        app.processEvents()
