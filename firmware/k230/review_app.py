"""Drag a local video onto the viewer. Launch with the desktop Python environment."""
import argparse
from bisect import bisect_right
from itertools import accumulate
import os
from pathlib import Path
import sys
import time

from review_i18n import LANGUAGES, clip_title, error_text, language, preference, set_language, tr
from PySide6.QtCore import QPointF, QRectF, Qt, QThread, QTimer, Signal
from PySide6.QtGui import QColor, QIcon, QImage, QPainter, QPen, QPolygonF, QShortcut
from PySide6.QtWidgets import (QApplication, QCheckBox, QFileDialog, QFrame,
                               QHBoxLayout, QLabel, QListWidget, QListWidgetItem,
                               QMessageBox, QProgressBar, QPushButton, QSizePolicy, QVBoxLayout, QWidget)

from script_review import Script
from video_review import DEFAULT_HOME, Engine, analyze
from video_library import Stars, demo_matches, demo_playlist, discover, local_video, results, shuffled_round
from review_network import NetworkPanel, ScoreStrip, graph_guide
from review_widgets import (CORAL, GOLD, LANDINGS, MINT, ROUTES, Gallery, Menu,
                            PlaylistEditor, Readings, StarButton, explanation, show_guide, toggle_star)

LINKS = ((0, 1), (0, 2), (1, 3), (2, 4), (3, 5), (4, 6), (5, 6), (5, 7),
         (7, 9), (6, 8), (8, 10), (5, 11), (6, 12), (11, 12), (11, 13),
         (13, 15), (12, 14), (14, 16))
STATES = dict(UPRIGHT='身体直立', BENDING_OR_LOW='弯腰或低姿态', LYING_SLOW='低位停留',
              FALL_CANDIDATE='疑似下落，观察中', FALL_CONFIRMED='规则确认', EMPTY='未追踪到人体')
REVIEWS = dict(POSE='姿态变化', EDGE='画面下缘运动', LOW='持续低位', LOSS='追踪中断后运动')
STYLE = """
QWidget {background:#0a111c; color:#f1f6fb; font-size:14px;}
QLabel, QCheckBox {background:transparent;}
QLabel#title {font-size:21px; font-weight:700;}
QLabel#minor {color:#a2b5c9; font-size:13px;}
QLabel#section {font-size:15px; font-weight:600;}
QLabel#value {font-size:21px; font-weight:650;}
QLabel#clock {font-family:Menlo,monospace; font-size:13px; color:#c4d4e2;}
QFrame#card {background:#111d2b; border:1px solid #2a394b; border-radius:15px;}
QPushButton, QComboBox {background:#182535; border:1px solid #344659; border-radius:8px;
 padding:8px 13px; font-weight:550; min-height:18px;}
QComboBox::drop-down {border:0; width:22px;}
QPushButton:hover, QComboBox:hover {background:#2f455b;}
QPushButton:pressed {background:#192838;}
QPushButton#primary {background:#56e8c5;color:#082522;border-color:#56e8c5;font-weight:700;}
QPushButton#primary:hover {background:#88efda;}
QPushButton#link {color:#94c9ff; background:transparent; padding:0; border:none; font-size:13px;}
QPushButton#tab {background:#0b1420;color:#b2c3d3;border:0;padding:8px 14px;font-size:15px;}
QPushButton#tab:hover {background:#1e3041;}
QPushButton#tab:checked {background:#15423f;color:#56e8c5;}
QFrame#tabs {border:1px solid #304154;border-radius:12px;background:#0b1420;}
QLabel#key {color:#d6e3f2;background:#182535;border:1px solid #344659;border-radius:5px;
           padding:2px 7px;font-size:12px;font-weight:600;}
QPushButton#link:hover {color:#ffffff;}
QPushButton:disabled, QComboBox:disabled, QPushButton#primary:disabled {background:#1e2a37; color:#798da3; border-color:#253546;}
QListWidget {background:transparent; border:0; outline:none;}
QScrollBar:vertical {background:transparent;width:10px;}
QScrollBar::handle:vertical {background:#375063;min-height:30px;border-radius:5px;}
QScrollBar::add-line:vertical, QScrollBar::sub-line:vertical {height:0;}
QScrollBar::add-page:vertical, QScrollBar::sub-page:vertical {background:transparent;}
QListWidget::item {background:#1e3041; border-radius:8px; padding:10px 8px; margin-bottom:6px;}
QListWidget::item:selected, QListWidget::item:hover {background:#2d455a;}
QProgressBar {border:0; background:#253649; border-radius:3px; height:6px;}
QProgressBar::chunk {background:#56e8c5; border-radius:3px;}
"""


def stamp(ms):
    return '%02d:%02d.%03d' % (ms//60000, ms//1000 % 60, ms % 1000)


def confirmation_title(event):
    return tr('规则确认摔倒') if event.rule else tr('复核确认摔倒')


def same_fall(frame, event):
    """Preserve the last marker's color briefly for one uninterrupted track."""
    return (event.confirmed and 0 < frame.t-event.t <= 1500
            and frame.state != 'UPRIGHT' and len(frame.poses) == 1
            and frame.metrics is not None
            and frame.metrics.track_id == (event.event_track if event.rule else event.landing_track))


def marker_name(kind, frame):
    if kind == 'RULE':
        return tr(ROUTES[frame.route])
    if kind in LANDINGS:
        return tr('落地复核  ·  ')+tr(LANDINGS[kind])
    return tr('疑似  ·  ')+tr(REVIEWS[kind])


def label(text, role='minor'):
    widget = QLabel(text)
    widget.setTextFormat(Qt.PlainText)
    widget.setObjectName(role)
    return widget


def button(text, callback, primary=False):
    widget = QPushButton(text)
    widget.setObjectName('primary' if primary else 'button')
    widget.setCursor(Qt.PointingHandCursor)
    widget.setFocusPolicy(Qt.NoFocus)
    widget.clicked.connect(callback)
    return widget


def card(layout, margin=18):
    panel = QFrame()
    panel.setObjectName('card')
    layout.addWidget(panel)
    inner = QVBoxLayout(panel)
    inner.setContentsMargins(margin, margin, margin, margin)
    inner.setSpacing(12)
    return inner


class Worker(QThread):
    progress = Signal(int)

    def __init__(self, home, device):
        super().__init__()
        self.home, self.device, self.engine = home, device, None
        self.script = None
        self.clip = self.error = None

    def run(self):
        try:
            os.environ['YOLO_VERBOSE'] = 'false'
            if not self.engine:
                self.engine = Engine(self.home, self.device)
            self.clip = analyze(self.engine, self.path, 'auto',
                                self.progress.emit, self.isInterruptionRequested,
                                self.entry if self.entry and not self.entry.local else None,
                                script=self.script)
        except InterruptedError:
            pass
        except Exception as exc:
            self.error = str(exc) or type(exc).__name__


class Stage(QWidget):
    clicked = Signal()

    def __init__(self):
        super().__init__()
        self.setMinimumSize(410, 260)
        self.clip = None
        self.index = 0
        self.overlay = True
        self.after_confirmation = False
        self.busy = False
        self.setCursor(Qt.PointingHandCursor)

    def mousePressEvent(self, event):
        if not self.busy:
            self.clicked.emit()

    def paintEvent(self, event):
        p = QPainter(self)
        p.setRenderHints(QPainter.Antialiasing | QPainter.SmoothPixmapTransform)
        p.setPen(Qt.NoPen)
        p.setBrush(QColor('#080f17'))
        p.drawRoundedRect(self.rect(), 11, 11)
        w, h = self.width(), self.height()
        if not self.clip:
            p.translate(w/2, h/2-22)
            p.setPen(QPen(QColor(MINT), 2.5))
            p.setBrush(QColor('#102d2e'))
            p.drawRoundedRect(QRectF(-36, -42, 72, 52), 12, 12)
            p.setBrush(QColor(MINT))
            p.drawPolygon(QPolygonF([QPointF(-5, -25), QPointF(9, -16), QPointF(-5, -7)]))
            for y, size, color, text in [
                (26, 21, '#f2f8ff', tr('正在分析视频') if self.busy else tr('将 MP4 拖到这里')),
                (62, 14, '#a2b5c9', tr('正在提取人体姿态与运动轨迹') if self.busy
                 else tr('或点此选择本地视频，最长 10 分钟'))]:
                font = p.font()
                font.setPixelSize(size)
                font.setBold(size > 16)
                p.setFont(font)
                p.setPen(QColor(color))
                p.drawText(QRectF(-220, y, 440, 30), Qt.AlignCenter, text)
            return
        frame = self.clip.frames[self.index]
        scale = min(w/640, h/480)
        p.translate((w-640*scale)/2, (h-480*scale)/2)
        p.scale(scale, scale)
        img = self.clip.image(self.index)
        p.drawImage(QRectF(0, 0, 640, 480), QImage(img.data, 320, 240, 960, QImage.Format_BGR888))
        if self.overlay:
            confirmed = frame.confirmed or self.after_confirmation or frame.state == 'FALL_CONFIRMED'
            color = CORAL if confirmed else GOLD if frame.review else MINT
            for pose in frame.poses:
                pts = [QPointF(x, y) if c >= .25 else None for x, y, c in pose]
                for width, ink in [(4.5, '#90202d37'), (2.5, color)]:
                    p.setPen(QPen(QColor(ink), width))
                    for a, b in LINKS:
                        if pts[a] is not None and pts[b] is not None:
                            p.drawLine(pts[a], pts[b])
                p.setPen(QPen(QColor('#0a2531'), 1.2))
                p.setBrush(QColor('#ffffff'))
                for point in pts:
                    if point is not None:
                        p.drawEllipse(point, 3.2, 3.2)


class Timeline(QWidget):
    seek = Signal(int)

    def __init__(self):
        super().__init__()
        self.setFixedHeight(26)
        self.setCursor(Qt.PointingHandCursor)
        self.end = self.pos = 0
        self.marks = []

    def paintEvent(self, event):
        p = QPainter(self)
        p.setRenderHint(QPainter.Antialiasing)
        p.setPen(Qt.NoPen)
        span = self.width()-16
        p.setBrush(QColor('#35485d'))
        p.drawRoundedRect(8, 10, span, 6, 3, 3)
        if self.end:
            x = span*self.pos/self.end
            p.setBrush(QColor(MINT))
            p.drawRoundedRect(QRectF(8, 10, x, 6), 3, 3)
            for ms, kind in self.marks:
                p.setBrush(QColor(GOLD if kind in REVIEWS else CORAL))
                p.drawRoundedRect(QRectF(6+span*ms/self.end, 3, 4, 20), 2, 2)
            p.setBrush(QColor('#ffffff'))
            p.drawEllipse(QPointF(8+x, 13), 6, 6)

    def mousePressEvent(self, event):
        if self.end:
            self.seek.emit(round(self.end*(event.position().x()-8)/(self.width()-16)))

    mouseMoveEvent = mousePressEvent


class Viewer(QWidget):
    def __init__(self, home=DEFAULT_HOME, device=None):
        super().__init__()
        set_language(preference(home))
        self.setAcceptDrops(True)
        self.resize(1240, 784)
        self.library = list(discover(home))
        self.stars = Stars(home, self.library)
        self.gallery = None
        self.entry = None
        self.queue = []
        self.worker = Worker(home, device)
        self.worker.finished.connect(self.loaded)
        self.buffer = Worker(home, device)
        self.buffer.finished.connect(self.buffered)
        self.prefetching = self.demo_active = False
        self.custom = self.shuffle = False
        self.next_round = None
        self.timer = QTimer(self)
        self.timer.setInterval(16)
        self.timer.timeout.connect(self.tick)
        self.closing = False
        self.times = []
        root = QVBoxLayout(self)
        root.setContentsMargins(20, 14, 20, 12)
        root.setSpacing(12)
        header = QHBoxLayout()
        header.setSpacing(8)
        root.addLayout(header)
        brand = label('')
        brand.setPixmap(QIcon(str(Path(__file__).with_name('vision.svg'))).pixmap(44, 44))
        header.addWidget(brand)
        self.brand_title = label('', 'title')
        header.addWidget(self.brand_title)
        header.addStretch()
        tabs = QFrame()
        tabs.setObjectName('tabs')
        tabbar = QHBoxLayout(tabs)
        tabbar.setContentsMargins(4, 4, 4, 4)
        tabbar.setSpacing(2)
        self.tabs = []
        for i in range(2):
            tab = button('', lambda checked=False, mode=i: self.set_view(mode))
            tab.setObjectName('tab')
            tab.setCheckable(True)
            tab.setChecked(i == 0)
            tabbar.addWidget(tab)
            self.tabs.append(tab)
        header.addWidget(tabs)
        header.addStretch()
        self.demo = button('', self.toggle_demo, True)
        self.demo.setVisible(bool(self.library))
        self.playlist = button('', self.customize)
        self.examples = button('', self.browse)
        self.examples.setVisible(bool(self.library or self.stars.items))
        self.choose = button('', self.pick, not self.library)
        self.scripts = button('', self.script_dialog)
        if sys.platform != 'darwin':
            self.scripts.hide()
        for item in (self.scripts, self.demo, self.playlist, self.examples, self.choose):
            header.addWidget(item)
        self.language_menu = Menu()
        self.language_menu.setAccessibleName('Language / 語言 / 语言')
        self.language_menu.setFocusPolicy(Qt.NoFocus)
        for code, name in LANGUAGES.items():
            self.language_menu.addItem(name, code)
        self.language_menu.setCurrentIndex(self.language_menu.findData(language()))
        self.language_menu.currentIndexChanged.connect(self.change_language)
        header.addWidget(self.language_menu)
        self.body = body = QHBoxLayout()
        body.setSpacing(16)
        root.addLayout(body, 1)
        left = card(body, 14)
        top = QHBoxLayout()
        left.addLayout(top)
        self.star = StarButton()
        self.star.clicked.connect(self.toggle_star)
        top.addWidget(self.star)
        self.filename = label('', 'section')
        self.filename.setMinimumWidth(80)
        self.filename.setSizePolicy(QSizePolicy.Ignored, QSizePolicy.Preferred)
        top.addWidget(self.filename, 1)
        self.previous = button('', lambda: self.neighbor(-1))
        self.following = button('', lambda: self.neighbor(1))
        self.recompute = button('', self.reload)
        for w in (self.previous, self.following, self.recompute):
            w.setObjectName('link')
            top.addWidget(w)
            top.addSpacing(8)
        self.skeleton = QCheckBox('')
        self.skeleton.setChecked(True)
        self.skeleton.toggled.connect(self.overlay)
        top.addWidget(self.skeleton)
        self.stage = Stage()
        self.stage.clicked.connect(self.stage_click)
        left.addWidget(self.stage, 1)
        self.compare = QWidget()
        row = QHBoxLayout(self.compare)
        row.setContentsMargins(0, 0, 0, 0)
        self.script_name = label('')
        self.script_result = label('', 'section')
        self.script_jump = button('', self.inspect_script)
        self.script_jump.setObjectName('link')
        row.addWidget(self.script_name)
        row.addStretch()
        row.addWidget(self.script_result)
        row.addWidget(self.script_jump)
        left.addWidget(self.compare)
        self.compare.hide()
        self.progress = QProgressBar()
        self.progress.setTextVisible(False)
        self.progress.hide()
        self.worker.progress.connect(self.progress.setValue)
        left.addWidget(self.progress)
        self.strip = ScoreStrip()
        self.strip.seek.connect(self.seek)
        self.strip.hide()
        left.addWidget(self.strip)
        self.timeline = Timeline()
        self.timeline.seek.connect(self.seek)
        left.addWidget(self.timeline)
        controls = QHBoxLayout()
        left.addLayout(controls)
        self.play = button('', self.toggle, True)
        self.play.setMinimumWidth(78)
        self.back = button('', lambda: self.step(-1))
        self.forward = button('', lambda: self.step(1))
        self.speed = Menu()
        self.speed.addItems(['0.25x', '0.5x', '1.0x', '1.5x'])
        self.speed.setCurrentIndex(2)
        self.speed.activated.connect(self.restart_clock)
        for widget in (self.play, self.back, self.forward, self.speed):
            controls.addWidget(widget)
        controls.addStretch()
        self.clock = label('00:00.000 / 00:00.000', 'clock')
        controls.addWidget(self.clock)
        self.side = side = QWidget()
        side.setFixedWidth(368)
        body.addWidget(side)
        self.network = NetworkPanel()
        self.network.seek.connect(self.seek)
        self.network.guide.connect(self.guide_dialog)
        self.network.read_graph.connect(self.read_graph)
        body.addWidget(self.network)
        self.network.hide()
        body.setStretch(0, 1)
        right = QVBoxLayout(side)
        right.setContentsMargins(0, 0, 0, 0)
        right.setSpacing(8)
        summary = card(right, 14)
        summary.setSpacing(6)
        line = QHBoxLayout()
        summary.addLayout(line)
        self.summary_title = label('', 'section')
        line.addWidget(self.summary_title)
        line.addStretch()
        self.coverage = label('')
        self.coverage.setMinimumWidth(186)
        self.coverage.setAlignment(Qt.AlignRight | Qt.AlignVCenter)
        line.addWidget(self.coverage)
        self.verdict = label('', 'value')
        summary.addWidget(self.verdict)
        self.detail = label('')
        self.detail.setWordWrap(True)
        self.detail.setMinimumHeight(40)
        summary.addWidget(self.detail)
        now = card(right, 14)
        now.setSpacing(6)
        line = QHBoxLayout()
        now.addLayout(line)
        self.state = label('', 'section')
        line.addWidget(self.state, 1)
        self.guide = button('', self.guide_dialog)
        self.guide.setObjectName('link')
        line.addWidget(self.guide)
        self.tracks = label('')
        now.addWidget(self.tracks)
        self.readings = Readings()
        now.addWidget(self.readings, 1)
        right.setStretch(1, 3)
        marks = card(right, 12)
        marks.setSpacing(6)
        line = QHBoxLayout()
        marks.addLayout(line)
        self.events_title = label('', 'section')
        line.addWidget(self.events_title)
        line.addStretch()
        self.hint = label('')
        line.addWidget(self.hint)
        self.items = QListWidget()
        self.items.setMinimumHeight(60)
        self.items.setStyleSheet('QListWidget::item {padding:4px 9px; margin-bottom:3px;}')
        self.items.itemClicked.connect(self.jump)
        self.items.itemActivated.connect(self.jump)
        marks.addWidget(self.items)
        right.setStretch(2, 1)
        self.csv = button('', lambda: self.save(False))
        self.board = button('', lambda: self.save(True))
        exports = QHBoxLayout()
        right.addLayout(exports)
        exports.addWidget(self.csv)
        exports.addWidget(self.board)
        self.shortcuts = QWidget()
        row = QHBoxLayout(self.shortcuts)
        row.setContentsMargins(0, 0, 0, 0)
        row.setSpacing(7)
        row.addStretch()
        self.shortcut_labels = []
        modifier = "⌘" if sys.platform == "darwin" else "Ctrl"
        for keys, title in [('空格', '播放 / 暂停'), ('←  →', '逐帧查看'), ('S', '星标'),
                            ('N', '切换视图'), (modifier+' L', '片库'), (modifier+' O', '打开视频'),
                            ('Esc', '结束演示')]:
            for source, role in ((keys, 'key'), (title, 'minor')):
                widget = label('', role)
                self.shortcut_labels.append((widget, source))
                row.addWidget(widget)
            row.addSpacing(12)
        row.addStretch()
        root.addWidget(self.shortcuts)
        self.footer = label('')
        self.footer.hide()
        root.addWidget(self.footer)
        self.notice = QTimer(self)
        self.notice.setSingleShot(True)
        self.notice.timeout.connect(self.hide_notice)
        self.retranslate()
        self.set_ready(False)
        for key, slot in [('N', lambda: self.set_view(int(self.network.isHidden()))),
                          ('S', self.toggle_star), ('Space', self.toggle), ('Left', lambda: self.step(-1)),
                          ('Right', lambda: self.step(1)), ('Ctrl+O', self.pick),
                          ('Ctrl+L', self.browse), ('Escape', self.stop_demo)]:
            shortcut = QShortcut(key, self, activated=slot)
            shortcut.setAutoRepeat(key in ('Left', 'Right'))

    def change_language(self, index):
        code = self.language_menu.itemData(index)
        if code == language():
            return
        try:
            set_language(code, self.worker.home)
        except OSError as exc:
            self.language_menu.setCurrentIndex(self.language_menu.findData(language()))
            QMessageBox.warning(self, tr('无法保存语言设置'), str(exc))
            return
        self.hide_notice()
        if self.gallery:
            # The gallery is modal, so a change is only possible between visits.
            self.gallery.deleteLater()
            self.gallery = None
        self.retranslate()
        self.sync_star()
        if self.stage.clip:
            self.present(self.stage.index, translating=True)
        else:
            self.network.clear()
            self.readings.reset()
            self.stage.update()

    def retranslate(self):
        self.setWindowTitle(tr('TapCall  ·  摔倒检测回放'))
        QApplication.instance().setApplicationDisplayName(tr('TapCall 摔倒检测'))
        self.brand_title.setText(tr('视觉摔倒检测'))
        self.tabs[0].setText(tr('检测回放'))
        self.tabs[1].setText(tr('神经网络'))
        for widget, source in self.shortcut_labels:
            widget.setText(tr(source))
        self.demo.setText(tr('结束演示') if self.demo_active else tr('开始演示'))
        self.demo.setToolTip(tr('停止循环并查看当前视频的整段结果') if self.demo_active else
                             tr('循环播放精选摔倒与日常片段，按 Esc 结束'))
        self.playlist.setText(tr('自选轮播'))
        self.examples.setText(tr('演示片库   {0}', len(self.library)))
        self.choose.setText(tr('选择视频'))
        self.scripts.setToolTip(tr('导入本机 Python 脚本，与内置检测对比。请先结束轮播。'))
        self.previous.setText(tr('上一段'))
        self.following.setText(tr('下一段'))
        self.recompute.setText(tr('重新分析'))
        self.recompute.setToolTip(tr('从视频重新提取姿态，跳过片库缓存'))
        self.skeleton.setText(tr('显示骨架'))
        self.guide.setText(tr('判定说明'))
        self.events_title.setText(tr('事件定位'))
        self.csv.setText(tr('导出指标 CSV'))
        self.board.setText(tr('导出板端复测片段'))
        self.board.setToolTip(tr('导出当前帧附近的短片段。内含视频和本地模型，请勿上传。'))
        self.readings.setAccessibleName(tr('逐帧检测指标'))
        self.strip.setAccessibleName(tr('时序分曲线，空白表示未计算，点击跳到相应时间'))
        self.network.retranslate()
        self.back.setText(tr('上一帧') if self.network.isHidden() else tr('退帧'))
        self.forward.setText(tr('下一帧') if self.network.isHidden() else tr('进帧'))
        self.play.setText(tr('暂停') if self.timer.isActive() else
                          tr('重播') if self.times and self.stage.index == len(self.times)-1 else tr('播放'))
        self.script_labels(self.worker.script)
        if not self.stage.clip:
            self.filename.setText(tr('等待视频'))
            self.verdict.setText(tr('等待分析'))
            self.state.setText(tr('逐帧指标'))
            self.tracks.setText(tr('人体追踪  /  暂无数据'))
            self.hint.setText(tr('点击定位'))
            self.summary_title.setText(tr('整段结果'))
            self.detail.setText(tr('疑似事件仅供人工复核。'))
            self.coverage.setText(tr('打开视频后自动检测'))

    def set_view(self, mode):
        for i, tab in enumerate(self.tabs):
            tab.setChecked(i == mode)
        # Hide the outgoing pane first so Qt never sizes the window for both.
        (self.side if mode else self.network).hide()
        self.strip.setVisible(bool(mode))
        self.back.setText(tr('退帧') if mode else tr('上一帧'))
        self.forward.setText(tr('进帧') if mode else tr('下一帧'))
        self.play.setMinimumWidth(58 if mode else 78)
        (self.network if mode else self.side).show()
        self.body.setStretch(0, 42 if mode else 1)
        self.body.setStretch(2, 58 if mode else 0)
        self.set_ready(bool(self.stage.clip))
        if self.stage.clip:
            self.show_frame(self.stage.index)

    def hide_notice(self):
        self.footer.hide()
        self.shortcuts.show()

    def notify(self, message):
        self.shortcuts.hide()
        self.footer.setText(message)
        self.footer.show()
        self.notice.start(4500)

    def sync_star(self):
        self.examples.setVisible(bool(self.library or self.stars.items))
        self.star.setVisible(bool(self.star_entry))
        self.star.update_state(bool(self.star_entry and self.star_entry.key in self.stars.items))

    def toggle_star(self):
        if self.star_entry and toggle_star(self, self.stars, self.star_entry):
            self.sync_star()

    def set_ready(self, ready):
        self.star_entry = None
        if ready:
            path = self.stage.clip.path
            self.star_entry = (self.entry or next((e for e in self.library if e.path == path), None)
                               or local_video(path))
        self.sync_star()
        for w in (self.play, self.back, self.forward, self.csv, self.speed, self.skeleton):
            w.setEnabled(ready)
        self.board.setEnabled(ready and bool(self.stage.clip.params))
        for widget in (self.previous, self.following):
            widget.setVisible(ready and not self.demo_active and self.entry in self.queue and len(self.queue) > 1)
        self.recompute.setVisible(ready and self.network.isHidden() and not self.demo_active and self.stage.clip.info.get('cached', False))

    def overlay(self, enabled):
        self.stage.overlay = enabled
        self.stage.update()

    def dragEnterEvent(self, event):
        urls = event.mimeData().urls()
        if not self.stage.busy and len(urls) == 1 and urls[0].isLocalFile():
            event.acceptProposedAction()

    def dropEvent(self, event):
        self.stop_demo()
        self.load(Path(event.mimeData().urls()[0].toLocalFile()))

    def stage_click(self):
        if self.stage.clip:
            self.toggle()
        else:
            self.pick()

    def read_graph(self):
        self.pause()
        graph_guide(self)

    def guide_dialog(self):
        self.pause()
        show_guide(self)

    def script_dialog(self):
        if self.stage.busy or self.demo_active or self.prefetching:
            return
        self.pause()
        current = self.worker.script
        box = QMessageBox(self)
        box.setWindowTitle(tr('检测脚本'))
        box.setTextFormat(Qt.PlainText)
        box.setText(tr('当前对比脚本  ') + current.name if current else tr('与内置检测逐帧对比'))
        box.setInformativeText(
            tr('仅导入可信的单文件 Python 脚本。脚本在本机隔离运行，每段视频重新开始。退出应用后清除选择。\n\n可使用示例中的 PoseFallDetector 类，或定义 detect(t_ms, people, grid) 返回 True 或 False。\n\n片库统计、右侧指标和板端导出始终使用内置算法。'))
        choose = box.addButton(tr('导入脚本'), QMessageBox.AcceptRole)
        sample = box.addButton(tr('另存示例'), QMessageBox.ActionRole)
        remove = box.addButton(tr('移除脚本'), QMessageBox.DestructiveRole) if current else None
        box.addButton(tr('取消'), QMessageBox.RejectRole)
        box.exec()
        clicked = box.clickedButton()
        try:
            if clicked == sample:
                target, _ = QFileDialog.getSaveFileName(self, tr('保存原规则示例'),
                    str(Path.home()/'Downloads/fall_example.py'), 'Python (*.py)')
                if target:
                    Path(target).write_bytes(Path(__file__).with_name('fall_logic.py').read_bytes())
                return
            if clicked == choose:
                path, _ = QFileDialog.getOpenFileName(self, tr('选择可信的检测脚本'),
                                                       str(Path.home()/'Downloads'), 'Python (*.py)')
                if path:
                    self.set_script(Script.read(Path(path)))
            elif remove is not None and clicked == remove:
                self.set_script(None)
        except (OSError, ValueError) as exc:
            QMessageBox.warning(self, tr('无法读取或保存脚本'), error_text(str(exc)))

    def set_script(self, script):
        self.worker.script = self.buffer.script = script
        self.compare.setVisible(bool(script))
        self.script_labels(script)
        if script and self.stage.clip:
            self.load(self.stage.clip.path, self.entry, use_cache=self.stage.clip.info['cached'])
        elif self.stage.clip:
            self.summary_title.setText(tr('整段结果'))
            self.stage.clip.script = None
            self.stage.clip.script_hits = []
            self.stage.clip.script_error = ''

    def script_labels(self, script):
        self.scripts.setText(tr('脚本对比中') if script else tr('检测脚本'))
        self.script_jump.hide()
        if script:
            name = self.script_name.fontMetrics().elidedText(script.name, Qt.ElideMiddle, 175)
            self.script_name.setText(tr('对比  ·  ') + name)
            self.script_name.setToolTip(script.name + '\nSHA-256  ' + script.digest)
            self.script_result.setText(tr('选择视频开始对比'))

    def inspect_script(self):
        clip = self.stage.clip
        if clip.script_error:
            self.pause()
            box = QMessageBox(self)
            box.setWindowTitle(tr('脚本错误'))
            box.setTextFormat(Qt.PlainText)
            box.setText(error_text(clip.script_error))
            box.exec()
        elif self.first_hit is not None:
            self.seek(self.times[self.first_hit])

    def show_comparison(self, index):
        clip = self.stage.clip
        if clip.script_error:
            self.script_result.setText(tr('脚本未完成'))
            self.script_result.setStyleSheet('color:'+GOLD)
            self.script_jump.setText(tr('查看错误'))
            self.script_jump.show()
            return
        seen = self.first_hit is not None and (not self.demo_active or index >= self.first_hit)
        status = tr('尚未检出') if self.demo_active and index+1 < len(clip.frames) else tr('未检出')
        if seen:
            status = tr('检出摔倒  ') + stamp(self.times[self.first_hit])
        self.script_result.setText(status)
        self.script_result.setStyleSheet('color:'+(CORAL if seen else MINT))
        self.script_jump.setText(tr('定位首次检出'))
        self.script_jump.setVisible(seen)

    def toggle_demo(self):
        if self.demo_active:
            self.stop_demo()
            return
        if self.stage.busy or self.prefetching:
            return
        playlist = demo_playlist(self.library, results(self.worker.home, self.library))
        if not playlist:
            self.pause()
            QMessageBox.information(self, tr('演示片库'), tr('缺少已验证的摔倒和日常片段，请重新生成本地片库索引。'))
            return
        self.begin_demo(playlist)

    def customize(self):
        if self.stage.busy or self.prefetching:
            return
        playing = self.timer.isActive()
        self.pause()
        editor = PlaylistEditor(self, self.worker.home, self.library)
        if editor.exec():
            self.stop_demo()
            self.begin_demo(editor.selected, custom=True, shuffle=editor.random_order())
        elif playing:
            self.toggle()
        self.sync_star()
        editor.deleteLater()

    def begin_demo(self, playlist, custom=False, shuffle=False):
        self.scripts.setEnabled(False)
        self.custom, self.shuffle = custom, shuffle
        self.next_round = None
        self.queue = shuffled_round(playlist) if shuffle else list(playlist)
        self.demo_active = True
        self.demo.show()
        self.demo.setText(tr('结束演示'))
        self.demo.setToolTip(tr('停止循环并查看当前视频的整段结果'))
        self.example(self.queue[0])

    def stop_demo(self):
        if not self.demo_active:
            return
        self.pause()
        self.demo_active = False
        self.scripts.setEnabled(not self.prefetching and not self.stage.busy)
        self.demo.setVisible(bool(self.library))
        self.demo.setText(tr('开始演示'))
        self.demo.setToolTip(tr('循环播放精选摔倒与日常片段，按 Esc 结束'))
        if self.prefetching:
            self.demo.setEnabled(False)
            self.playlist.setEnabled(False)
            self.buffer.requestInterruption()
        else:
            self.release_buffer()
        if self.stage.clip:
            self.present(self.stage.index)

    def release_buffer(self):
        if self.buffer.clip:
            self.buffer.clip.close()
            self.buffer.clip = None

    def buffered(self):
        self.prefetching = False
        self.playlist.setEnabled(not self.stage.busy)
        if not self.demo_active:
            self.scripts.setEnabled(not self.stage.busy)
            self.release_buffer()
            self.demo.setEnabled(not self.stage.busy)
        if self.closing:
            self.close()

    def advance_demo(self):
        if self.buffer.clip is None:
            self.stop_demo()
            self.notify(tr('下一段无法读取，轮播已结束。请检查本地片库。'))
            return
        self.stage.clip.close()
        if self.next_round is not None:
            self.queue, self.next_round = self.next_round, None
        self.entry = self.buffer.entry
        self.stage.clip, self.buffer.clip = self.buffer.clip, None
        self.present()
        self.restart_clock()

    def demo_status(self, frame, count):
        # Only reveal events reached on the video clock, including after a seek.
        n = self.stage.index+1
        tracked = self.tracked[self.stage.index]
        self.coverage.setText(tr('追踪 {0}/{1} 帧  {2:.0%}', tracked, n, tracked / n))
        self.reveal(count)
        self.hint.setText(tr('点击定位') if count else tr('等待事件'))
        event = self.stage.clip.first_confirmation
        if event and event.t <= frame.t:
            text, color = confirmation_title(event), CORAL
            description = explanation(self.stage.clip, live=True)
        elif count:
            text, color = tr('疑似摔倒'), GOLD
            description = tr('已检测到')+tr(REVIEWS[self.timeline.marks[-1][1]])+tr('，继续观察姿态与运动。')
        elif not frame.poses:
            text, color = tr('等待人体出现'), '#a2b5c9'
            description = tr('当前画面没有可用的人体轨迹。')
        elif frame.state == 'FALL_CANDIDATE':
            text, color = tr('下落观察中'), GOLD
            description = tr('已检测到快速下落，正在检查低位姿态是否持续。')
        else:
            text, color = tr('未触发检测'), MINT
            description = tr('正在追踪人体，尚未发现需要复核的事件。')
        if self.verdict.text() != text:
            self.verdict.setText(text)
            self.verdict.setStyleSheet('color:'+color)
        self.detail.setText(description)

    def browse(self):
        if self.stage.busy or not (self.library or self.stars.items):
            return
        self.stop_demo()
        self.pause()
        if not self.gallery:
            self.gallery = Gallery(self, self.worker.home, self.library)
        if self.gallery.exec():
            self.queue = self.gallery.visible.copy()
            self.example(self.gallery.chosen)
        self.sync_star()

    def example(self, entry):
        self.load(entry.path, entry, use_cache=True)

    def neighbor(self, delta):
        self.example(self.queue[(self.queue.index(self.entry)+delta) % len(self.queue)])

    def reload(self):
        if self.stage.clip:
            self.load(self.stage.clip.path, self.entry)

    def pick(self):
        self.stop_demo()
        if self.stage.busy:
            self.worker.requestInterruption()
            self.choose.setText(tr('正在取消'))
            return
        self.pause()
        path, _ = QFileDialog.getOpenFileName(self, tr('选择本地视频'), str(Path.home()/'Downloads'),
                                              tr('视频 (*.mp4 *.mov *.m4v *.MP4 *.MOV *.M4V)'))
        if path:
            self.load(Path(path))

    def load(self, path, entry=None, use_cache=False):
        if self.stage.busy:
            return
        self.pause()
        if self.stage.clip:
            self.stage.clip.close()
        self.stage.clip = None
        self.scripts.setEnabled(False)
        self.script_jump.hide()
        self.script_result.setStyleSheet('')
        self.script_result.setText(tr('正在对比'))
        self.times = []
        self.set_ready(False)
        self.items.clear()
        self.timeline.end = self.timeline.pos = 0
        self.timeline.marks = []
        self.timeline.update()
        self.clock.setText('00:00.000 / 00:00.000')
        self.progress.setValue(0)
        self.progress.show()
        self.choose.setText(tr('取消分析'))
        self.demo.setEnabled(False)
        self.playlist.setEnabled(False)
        self.examples.setEnabled(False)
        self.language_menu.setEnabled(False)
        self.stage.busy = True
        self.stage.update()
        self.entry = entry
        self.filename.setText(tr('正在准备演示') if self.demo_active else clip_title(entry) if entry else
                              self.filename.fontMetrics().elidedText(path.name, Qt.ElideMiddle, 320))
        self.filename.setToolTip(str(path))
        self.verdict.setText(tr('分析中'))
        self.verdict.setStyleSheet('')
        self.coverage.setText(tr('首次载入模型可能需要几秒钟'))
        self.state.setText(tr('等待结果'))
        self.state.setStyleSheet('')
        self.readings.reset()
        self.tracks.setText(tr('人体追踪  /  暂无数据'))
        self.detail.setText(tr('分析完成后自动播放。'))
        self.hint.setText(tr('正在查找事件'))
        self.hide_notice()
        self.network.clear()
        self.strip.clear()
        self.worker.path = path
        self.worker.entry = entry if use_cache else None
        self.worker.error = self.worker.clip = None
        self.worker.start()

    def loaded(self):
        self.language_menu.setEnabled(True)
        self.stage.busy = False
        self.stage.clip, self.worker.clip = self.worker.clip, None
        if self.closing:
            self.close()
            return
        self.progress.hide()
        self.scripts.setEnabled(not self.demo_active and not self.prefetching)
        self.demo.setEnabled(not self.prefetching)
        self.playlist.setEnabled(not self.prefetching)
        self.examples.setEnabled(True)
        self.choose.setText(tr('选择视频'))
        self.stage.update()
        clip = self.stage.clip
        if not clip:
            self.stop_demo()
            self.script_result.setText(tr('等待视频'))
            self.verdict.setText(tr('无法分析') if self.worker.error else tr('已取消'))
            self.coverage.setText(tr('请重新选择视频'))
            self.detail.setText(tr('支持 MP4、MOV 和 M4V'))
            self.hint.setText(tr('暂无事件'))
            if self.worker.error:
                QMessageBox.warning(self, tr('无法分析视频'), error_text(self.worker.error[:450]))
            return
        self.present()
        self.toggle()

    def present(self, index=0, translating=False):
        clip = self.stage.clip
        if self.demo_active and not self.custom and not demo_matches(self.entry, clip):
            self.demo_active = False
            self.scripts.setEnabled(True)
            self.demo.setText(tr('开始演示'))
            self.present(index)
            self.notify(tr('检测结果与片库索引不一致，已结束轮播。请重新分析片库。'))
            return
        self.set_ready(True)
        self.network.prepare(clip)
        self.strip.prepare(clip)
        self.items.clear()
        self.summary_title.setText((tr('内置判断') if self.demo_active else tr('内置结果')) if clip.script
                                   else (tr('当前判断') if self.demo_active else tr('整段结果')))
        if self.entry:
            self.filename.setText(self.filename.fontMetrics().elidedText(clip_title(self.entry), Qt.ElideMiddle, 315))
            self.filename.setToolTip(str(self.entry.path))
        self.times = [f.t for f in clip.frames]
        self.first_hit = next((i for i, hit in enumerate(clip.script_hits) if hit), None)
        self.timeline.end = self.times[-1]
        self.mark_times = [self.times[i] for i, _ in clip.events]
        self.timeline.marks = []
        if self.demo_active:
            position = self.queue.index(self.entry)
            name = tr('随机轮播') if self.shuffle else tr('自选轮播') if self.custom else tr('精选轮播')
            self.filename.setText(f'{name}    {position+1:02d} / {len(self.queue):02d}     {tr(self.entry.source)}  {self.entry.number}')
            self.filename.setToolTip(tr('按视频时间显示检测结果'))
            self.tracked = list(accumulate(int(bool(frame.poses)) for frame in clip.frames))
            self.hint.setText(tr('等待事件'))
            if translating:
                self.show_frame(index)
                return
            self.prefetching = True
            self.playlist.setEnabled(False)
            if self.shuffle and position == len(self.queue)-1:
                self.next_round = shuffled_round(self.queue, last=self.entry)
            self.buffer.entry = (self.next_round or self.queue)[(position+1) % len(self.queue)]
            self.buffer.path = self.buffer.entry.path
            self.buffer.error = self.buffer.clip = None
            self.buffer.start()
            self.show_frame(0)
            return
        tracked = sum(bool(f.poses) for f in clip.frames)
        if clip.first_confirmation:
            text, color = confirmation_title(clip.first_confirmation), CORAL
        elif clip.events:
            text, color = tr('疑似摔倒'), GOLD
        elif not tracked:
            text, color = tr('未追踪到人体'), GOLD
        else:
            text, color = tr('未触发检测'), MINT
        self.verdict.setText(text)
        self.verdict.setStyleSheet('color:'+color)
        self.coverage.setText(tr('追踪 {0}/{1} 帧  {2:.0%}', tracked, len(self.times), tracked / len(self.times)))
        self.detail.setText(explanation(clip))
        self.reveal(len(clip.events))
        self.hint.setText(tr('点击定位') if clip.events else tr('本段没有标记'))
        self.show_frame(index)

    def reveal(self, count):
        clip = self.stage.clip
        if self.items.count() > count:
            self.items.clear()
            self.timeline.marks.clear()
        for i, kind in clip.events[self.items.count():count]:
            frame = clip.frames[i]
            self.timeline.marks.append((frame.t, kind))
            item = QListWidgetItem(stamp(frame.t)+'      '+marker_name(kind, frame))
            item.setForeground(QColor(CORAL if frame.confirmed else GOLD))
            self.items.addItem(item)

    def show_frame(self, index):
        self.stage.index = index
        if self.stage.clip.script:
            self.show_comparison(index)
        self.stage.update()
        f = self.stage.clip.frames[index]
        self.clock.setText(stamp(f.t)+' / '+stamp(self.times[-1]))
        self.timeline.pos = f.t
        self.timeline.update()
        active = bisect_right(self.mark_times, f.t)-1
        if not self.network.isHidden():
            self.network.display(self.stage.clip, index, self.demo_active, active+1)
            self.strip.display(f.t, self.demo_active)
        if self.demo_active:
            self.demo_status(f, active+1)
        if active >= 0 and f.t-self.mark_times[active] > 1500:
            active = -1
        if self.items.currentRow() != active:
            self.items.setCurrentRow(active)
        clip = self.stage.clip
        self.stage.after_confirmation = active >= 0 and same_fall(f, clip.frames[clip.events[active][0]])
        confirmed = f.state == 'FALL_CONFIRMED' or f.confirmed or self.stage.after_confirmation
        title = tr(STATES[f.state])
        if f.confirmed:
            title = marker_name('RULE' if f.rule else f.landing, f)
        elif self.stage.after_confirmation:
            title = tr('确认后  ·  逐帧指标')
        elif f.review and not confirmed:
            title = marker_name(f.review, f)
        self.state.setText(title)
        self.state.setStyleSheet('color:'+ (CORAL if confirmed else GOLD if f.review or
                                             f.state == 'FALL_CANDIDATE' else '#f1f6fb'))
        track = tr('轨迹 {0}', f.metrics.track_id) if f.metrics else (
            tr('轨迹 {0} 已中断', f.landing_track) if f.landing_track is not None else tr('暂无轨迹'))
        suffix = tr('    当前 / 参考') if f.poses else ''
        self.tracks.setText(tr('第 {0} 帧  ·  追踪 {1} 人  ·  {2}{3}', f.index + 1, len(f.poses), track, suffix))
        # Keep the evidence inspectable when the recording ends after an occlusion.
        # The timestamp distinguishes that event from the untracked current frame.
        evidence = clip.frames[clip.events[active][0]] if active >= 0 else None
        if (not f.poses and f.motion_count is None and evidence
                and evidence.landing == 'OCCLUDED' and evidence.motion_count is not None):
            self.state.setText(tr('骨架中断  ·  复核记录'))
            self.tracks.setText(tr('第 {0} 帧无骨架    下列为 {1:.3f} 秒的记录', f.index + 1, evidence.t / 1000))
            self.readings.display(evidence, bool(clip.params))
        else:
            self.readings.display(f, bool(clip.params))

    def jump(self, item):
        self.pause()
        self.show_frame(self.stage.clip.events[self.items.row(item)][0])

    def step(self, delta):
        if self.times:
            self.pause()
            self.show_frame(max(0, min(len(self.times)-1, self.stage.index+delta)))

    def seek(self, ms):
        if self.times:
            self.pause()
            self.show_frame(max(0, bisect_right(self.times, ms)-1))

    def pause(self):
        self.timer.stop()
        self.play.setText(tr('播放'))

    def restart_clock(self):
        if self.times:
            self.start = time.monotonic()
            self.offset = self.times[self.stage.index]

    def toggle(self):
        if not self.times:
            return
        if self.timer.isActive():
            return self.pause()
        if self.stage.index == len(self.times)-1:
            self.show_frame(0)
        self.restart_clock()
        self.play.setText(tr('暂停'))
        self.timer.start()

    def tick(self):
        elapsed = (time.monotonic()-self.start)*1000*float(self.speed.currentText()[:-1])
        index = bisect_right(self.times, self.offset+elapsed)-1
        if index != self.stage.index:
            self.show_frame(index)
        if index == len(self.times)-1:
            if self.demo_active:
                if not self.prefetching:
                    self.advance_demo()
                return
            self.pause()
            self.play.setText(tr('重播'))

    def save(self, board):
        self.pause()
        clip = self.stage.clip
        target = clip.path.stem+('_replay.py' if board else '_review.csv')
        name, _ = QFileDialog.getSaveFileName(self, tr('导出到本机'), str(Path.home()/'Downloads'/target),
                                              'Python (*.py)' if board else 'CSV (*.csv)')
        if not name:
            return
        try:
            path = Path(name)
            if path.suffix.lower() != ('.py' if board else '.csv'):
                raise ValueError(tr('请选择正确的文件扩展名'))
            if board:
                start, end = clip.board(path, self.stage.index)
                QMessageBox.information(self, tr('已导出板端复测脚本'),
                    tr('{0} 至 {1}\n\n在板端 IDE 中打开并运行。UART 已关闭。片段从空历史开始，结果可能不同。文件包含视频和本地模型，请勿上传或设为启动脚本。', stamp(start), stamp(end)))
            else:
                clip.report(path)
                self.notify(tr('已导出检测记录    ')+self.footer.fontMetrics().elidedText(
                    path.name, Qt.ElideMiddle, 480))
        except Exception as exc:
            QMessageBox.warning(self, tr('导出失败'), error_text(str(exc)))

    def closeEvent(self, event):
        self.pause()
        self.stop_demo()
        if self.stage.busy or self.prefetching:
            self.closing = True
            self.worker.requestInterruption()
            event.ignore()
        elif self.stage.clip:
            self.stage.clip.close()
            self.stage.clip = None


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('file', type=Path, nargs='?')
    parser.add_argument('--home', type=Path, default=DEFAULT_HOME)
    parser.add_argument('--device', choices=('cpu', 'mps'))
    args = parser.parse_args()
    app = QApplication([sys.argv[0]])
    app.setApplicationName('TapCall Review')
    app.setWindowIcon(QIcon(str(Path(__file__).with_name('vision.svg'))))
    app.setStyle('Fusion')
    app.setStyleSheet(STYLE)
    viewer = Viewer(args.home.resolve(), args.device)
    viewer.show()
    if args.file:
        path = args.file.resolve()
        entry = next((e for e in viewer.library if e.path == path), None)
        if entry:
            viewer.queue = viewer.library
            viewer.example(entry)
        else:
            viewer.load(path)
    sys.exit(app.exec())


if __name__ == '__main__':
    main()
