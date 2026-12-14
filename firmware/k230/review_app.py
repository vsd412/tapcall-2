"""Drag a local video onto the viewer. Launch with the desktop Python environment."""
import argparse
from bisect import bisect_right
from pathlib import Path
import sys
import time

from PySide6.QtCore import QPointF, QRectF, Qt, QThread, QTimer, Signal
from PySide6.QtGui import QColor, QImage, QPainter, QPen, QPolygonF, QShortcut
from PySide6.QtWidgets import (QApplication, QCheckBox, QComboBox, QFileDialog, QFrame,
                               QHBoxLayout, QLabel, QListWidget, QListWidgetItem,
                               QMessageBox, QProgressBar, QPushButton, QVBoxLayout, QWidget)

from video_review import DEFAULT_HOME, Engine, analyze

LINKS = ((0, 1), (0, 2), (1, 3), (2, 4), (3, 5), (4, 6), (5, 6), (5, 7),
         (7, 9), (6, 8), (8, 10), (5, 11), (6, 12), (11, 12), (11, 13),
         (13, 15), (12, 14), (14, 16))
STATES = dict(UPRIGHT='身体直立', BENDING_OR_LOW='弯腰或低姿态', LYING_SLOW='低位停留',
              FALL_CANDIDATE='疑似下落，观察中', FALL_CONFIRMED='规则确认', EMPTY='未追踪到人体')
EVENTS = dict(POSE='姿态变化', EDGE='画面下缘运动', LOW='持续低位', LOSS='追踪中断后运动', RULE='规则确认')
MINT, GOLD, CORAL = '#53e0c4', '#ffd288', '#ff887f'
STYLE = """
QWidget {background:#0e151e; color:#f1f6fb; font-size:14px;}
QLabel, QCheckBox {background:transparent;}
QLabel#title {font-size:23px; font-weight:700;}
QLabel#minor {color:#a2b5c9; font-size:13px;}
QLabel#section {font-size:15px; font-weight:600;}
QLabel#value {font-size:21px; font-weight:650;}
QLabel#badge {color:#73e5cd; background:#133731; border-radius:12px; padding:5px 11px; font-weight:600; font-size:12px;}
QLabel#clock {font-family:Menlo,monospace; font-size:13px; color:#c4d4e2;}
QFrame#card {background:#172330; border:1px solid #283848; border-radius:15px;}
QPushButton, QComboBox {background:#223243; border:1px solid #344659; border-radius:8px;
 padding:8px 13px; font-weight:550; min-height:18px;}
QComboBox::drop-down {border:0; width:22px;}
QPushButton:hover, QComboBox:hover {background:#2f455b;}
QPushButton:pressed {background:#192838;}
QPushButton#primary {background:#53e0c4;color:#082522;border-color:#53e0c4;font-weight:700;}
QPushButton#primary:hover {background:#88efda;}
QPushButton:disabled, QComboBox:disabled, QPushButton#primary:disabled {background:#1e2a37; color:#798da3; border-color:#253546;}
QListWidget {background:transparent; border:0; outline:none;}
QListWidget::item {background:#1e3041; border-radius:8px; padding:10px 8px; margin-bottom:6px;}
QListWidget::item:selected, QListWidget::item:hover {background:#2d455a;}
QProgressBar {border:0; background:#253649; border-radius:3px; height:6px;}
QProgressBar::chunk {background:#53e0c4; border-radius:3px;}
"""


def stamp(ms):
    return '%02d:%02d.%03d' % (ms//60000, ms//1000 % 60, ms % 1000)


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


class Menu(QComboBox):
    def paintEvent(self, event):
        super().paintEvent(event)
        p = QPainter(self)
        p.setRenderHint(QPainter.Antialiasing)
        p.setPen(QPen(QColor('#adc1d4'), 1.8))
        p.translate(self.width()-15, self.height()/2)
        p.drawPolyline(QPolygonF([QPointF(-4, -2), QPointF(0, 2), QPointF(4, -2)]))


class Worker(QThread):
    progress = Signal(int)

    def __init__(self, home, device):
        super().__init__()
        self.home, self.device, self.engine = home, device, None
        self.clip = self.error = None

    def run(self):
        try:
            if not self.engine:
                self.engine = Engine(self.home, self.device)
            self.clip = analyze(self.engine, self.path, self.mode,
                                self.progress.emit, self.isInterruptionRequested)
        except InterruptedError:
            pass
        except Exception as exc:
            self.error = str(exc) or type(exc).__name__


class Stage(QWidget):
    clicked = Signal()

    def __init__(self):
        super().__init__()
        self.setMinimumSize(460, 300)
        self.clip = None
        self.index = 0
        self.overlay = True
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
                (26, 21, '#f2f8ff', '正在分析视频' if self.busy else '将 MP4 拖到这里'),
                (62, 14, '#a2b5c9', '正在提取人体姿态与运动轨迹' if self.busy
                 else '或点此选择本地视频，最长 10 分钟')]:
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
            color = CORAL if frame.state == 'FALL_CONFIRMED' else GOLD if frame.review else MINT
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
                p.setBrush(QColor(CORAL if kind == 'RULE' else GOLD))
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
        self.setWindowTitle('TapCall  ·  摔倒检测回放')
        self.setAcceptDrops(True)
        self.resize(1120, 740)
        self.worker = Worker(home, device)
        self.worker.finished.connect(self.loaded)
        self.timer = QTimer(self)
        self.timer.setInterval(16)
        self.timer.timeout.connect(self.tick)
        self.closing = False
        self.times = []
        root = QVBoxLayout(self)
        root.setContentsMargins(24, 20, 24, 16)
        root.setSpacing(16)
        header = QHBoxLayout()
        root.addLayout(header)
        header.addWidget(label('摔倒检测回放', 'title'))
        header.addSpacing(8)
        header.addWidget(label('本地分析   /   不发警报', 'badge'))
        header.addStretch()
        self.mode = Menu()
        self.mode.addItems(['画面自动识别', '完整画面', '仅右半幅'])
        self.mode.setToolTip('自动识别原名的 URFD 双画面预览。更改后会重新分析。')
        self.mode.activated.connect(self.reload)
        self.examples = Menu()
        self.examples.addItem('示例视频')
        for name, title in [('fall-03', '摔倒 03'), ('fall-18', '画面边缘 18'), ('adl-33', '日常活动 33')]:
            path = home/'clips'/(name+'-cam0.mp4')
            if path.is_file():
                self.examples.addItem(title, str(path))
        scene = home/'external/Actor 3/Fall/01.mp4'
        if scene.is_file():
            self.examples.addItem('室内广角', str(scene))
        self.examples.activated.connect(self.example)
        self.examples.setVisible(self.examples.count() > 1)
        self.choose = button('选择视频', self.pick, True)
        for item in (self.mode, self.examples, self.choose):
            header.addWidget(item)
        body = QHBoxLayout()
        body.setSpacing(16)
        root.addLayout(body, 1)
        left = card(body, 14)
        top = QHBoxLayout()
        left.addLayout(top)
        self.filename = label('等待视频', 'section')
        top.addWidget(self.filename, 1)
        self.skeleton = QCheckBox('显示骨架')
        self.skeleton.setChecked(True)
        self.skeleton.toggled.connect(self.overlay)
        top.addWidget(self.skeleton)
        self.stage = Stage()
        self.stage.clicked.connect(self.stage_click)
        left.addWidget(self.stage, 1)
        self.progress = QProgressBar()
        self.progress.setTextVisible(False)
        self.progress.hide()
        self.worker.progress.connect(self.progress.setValue)
        left.addWidget(self.progress)
        self.timeline = Timeline()
        self.timeline.seek.connect(self.seek)
        left.addWidget(self.timeline)
        controls = QHBoxLayout()
        left.addLayout(controls)
        self.play = button('播放', self.toggle, True)
        self.play.setMinimumWidth(78)
        self.back = button('上一帧', lambda: self.step(-1))
        self.forward = button('下一帧', lambda: self.step(1))
        self.speed = Menu()
        self.speed.addItems(['0.25x', '0.5x', '1.0x', '1.5x'])
        self.speed.setCurrentIndex(2)
        self.speed.activated.connect(self.restart_clock)
        for widget in (self.play, self.back, self.forward, self.speed):
            controls.addWidget(widget)
        controls.addStretch()
        self.clock = label('00:00.000 / 00:00.000', 'clock')
        controls.addWidget(self.clock)
        side = QWidget()
        side.setFixedWidth(286)
        body.addWidget(side)
        right = QVBoxLayout(side)
        right.setContentsMargins(0, 0, 0, 0)
        right.setSpacing(14)
        summary = card(right)
        summary.addWidget(label('整段检测结果', 'section'))
        self.verdict = label('等待分析', 'value')
        summary.addWidget(self.verdict)
        self.coverage = label('打开视频后自动检测')
        summary.addWidget(self.coverage)
        self.detail = label('疑似事件仅供人工复核。')
        self.detail.setWordWrap(True)
        summary.addWidget(self.detail)
        now = card(right)
        now.addWidget(label('当前画面', 'section'))
        self.state = label('暂无画面', 'value')
        now.addWidget(self.state)
        self.tracks = label('人体追踪  /  暂无数据')
        now.addWidget(self.tracks)
        marks = card(right)
        marks.addWidget(label('事件定位', 'section'))
        self.items = QListWidget()
        self.items.setMinimumHeight(62)
        self.items.itemClicked.connect(self.jump)
        self.items.itemActivated.connect(self.jump)
        marks.addWidget(self.items)
        self.hint = label('点击事件可跳到相应画面')
        marks.addWidget(self.hint)
        self.csv = button('导出检测记录  CSV', lambda: self.save(False))
        self.board = button('导出板端复测片段', lambda: self.save(True))
        self.board.setToolTip('导出当前帧附近的短片段。内含视频和本地模型，请勿上传。')
        right.addWidget(self.csv)
        right.addWidget(self.board)
        self.footer = label('空格播放或暂停     左右键逐帧查看     本机推理与板端结果可能不同')
        root.addWidget(self.footer)
        self.set_ready(False)
        for key, slot in [('Space', self.toggle), ('Left', lambda: self.step(-1)),
                          ('Right', lambda: self.step(1)), ('Ctrl+O', self.pick)]:
            QShortcut(key, self, activated=slot)

    def set_ready(self, ready):
        for w in (self.play, self.back, self.forward, self.csv, self.speed, self.skeleton):
            w.setEnabled(ready)
        self.board.setEnabled(ready and bool(self.stage.clip.params))

    def overlay(self, enabled):
        self.stage.overlay = enabled
        self.stage.update()

    def dragEnterEvent(self, event):
        urls = event.mimeData().urls()
        if not self.stage.busy and len(urls) == 1 and urls[0].isLocalFile():
            event.acceptProposedAction()

    def dropEvent(self, event):
        self.load(Path(event.mimeData().urls()[0].toLocalFile()))

    def stage_click(self):
        if self.stage.clip:
            self.toggle()
        else:
            self.pick()

    def example(self, index):
        if index:
            self.examples.setCurrentIndex(0)
            self.mode.setCurrentIndex(0)
            self.load(Path(self.examples.itemData(index)))

    def reload(self):
        if self.stage.clip:
            self.load(self.stage.clip.path)

    def pick(self):
        if self.stage.busy:
            self.worker.requestInterruption()
            self.choose.setText('正在取消')
            return
        self.pause()
        path, _ = QFileDialog.getOpenFileName(self, '选择本地视频', str(Path.home()/'Downloads'),
                                              '视频 (*.mp4 *.mov *.m4v *.MP4 *.MOV *.M4V)')
        if path:
            self.load(Path(path))

    def load(self, path):
        if self.stage.busy:
            return
        self.pause()
        if self.stage.clip:
            self.stage.clip.close()
        self.stage.clip = None
        self.times = []
        self.set_ready(False)
        self.items.clear()
        self.timeline.end = self.timeline.pos = 0
        self.timeline.marks = []
        self.timeline.update()
        self.clock.setText('00:00.000 / 00:00.000')
        self.progress.setValue(0)
        self.progress.show()
        self.choose.setText('取消分析')
        self.mode.setEnabled(False)
        self.examples.setEnabled(False)
        self.stage.busy = True
        self.stage.update()
        self.filename.setText(self.filename.fontMetrics().elidedText(path.name, Qt.ElideMiddle, 320))
        self.filename.setToolTip(str(path))
        self.verdict.setText('分析中')
        self.verdict.setStyleSheet('')
        self.coverage.setText('首次载入模型可能需要几秒钟')
        self.state.setText('等待结果')
        self.tracks.setText('人体追踪  /  暂无数据')
        self.detail.setText('分析完成后自动播放。')
        self.hint.setText('正在查找事件')
        self.footer.setText('视频在本机处理。关闭视频时清除临时缓存。')
        self.worker.path = path
        self.worker.mode = ('auto', 'full', 'right')[self.mode.currentIndex()]
        self.worker.error = self.worker.clip = None
        self.worker.start()

    def loaded(self):
        self.stage.busy = False
        self.stage.clip, self.worker.clip = self.worker.clip, None
        if self.closing:
            self.close()
            return
        self.progress.hide()
        self.mode.setEnabled(True)
        self.examples.setEnabled(True)
        self.choose.setText('选择视频')
        self.stage.update()
        clip = self.stage.clip
        if not clip:
            self.verdict.setText('无法分析' if self.worker.error else '已取消')
            self.coverage.setText('请重新选择视频')
            self.detail.setText('支持 MP4、MOV 和 M4V')
            self.hint.setText('暂无事件')
            if self.worker.error:
                QMessageBox.warning(self, '无法分析视频', self.worker.error[:450])
            return
        self.set_ready(True)
        self.times = [f.t for f in clip.frames]
        self.timeline.end = self.times[-1]
        self.timeline.marks = [(self.times[i], k) for i, k in clip.events]
        self.mark_times = [ms for ms, _ in self.timeline.marks]
        tracked = sum(bool(f.poses) for f in clip.frames)
        rule = any(f.rule for f in clip.frames)
        if rule:
            text, color = '规则确认摔倒', CORAL
        elif clip.events:
            text, color = '疑似摔倒', GOLD
        elif not tracked:
            text, color = '未追踪到人体', GOLD
        else:
            text, color = '未触发检测', MINT
        self.verdict.setText(text)
        self.verdict.setStyleSheet('color:'+color)
        self.coverage.setText(f'追踪到人体的帧数   {tracked} / {len(self.times)}')
        message = ('实验结果，仅供复核。未发送警报。' if clip.events else
                   '人体追踪不足，请检查取景或遮挡。' if tracked < len(self.times)/2 else
                   '未发现事件，仍可能漏检。')
        self.detail.setText(message if clip.params else '仅运行规则。未载入本地时序模型。')
        for ms, kind in self.timeline.marks:
            item = QListWidgetItem(stamp(ms)+'    '+EVENTS[kind])
            item.setForeground(QColor(CORAL if kind == 'RULE' else GOLD))
            self.items.addItem(item)
        self.hint.setText('点击事件可跳到相应画面' if clip.events else '本段没有标记')
        info = clip.info
        view = '右半幅' if info['right'] else '完整画面'
        clock = '同步时间' if info['sync'] else '估算时间' if info.get('estimated') else '视频时间'
        self.footer.setText(f"{view}    {info['width']} × {info['height']}    {clock}      "
                            '空格播放或暂停     左右键逐帧查看     本机推理与板端结果可能不同')
        self.show_frame(0)
        self.toggle()

    def show_frame(self, index):
        self.stage.index = index
        self.stage.update()
        f = self.stage.clip.frames[index]
        self.clock.setText(stamp(f.t)+' / '+stamp(self.times[-1]))
        self.timeline.pos = f.t
        self.timeline.update()
        active = bisect_right(self.mark_times, f.t)-1
        if active >= 0 and f.t-self.mark_times[active] > 1500:
            active = -1
        if self.items.currentRow() != active:
            self.items.setCurrentRow(active)
        self.state.setText(STATES[f.state] if f.state == 'FALL_CONFIRMED' or not f.review else '疑似摔倒')
        self.state.setStyleSheet('color:'+ (CORAL if f.state == 'FALL_CONFIRMED' else GOLD if f.review else '#f1f6fb'))
        self.tracks.setText(f'原片第 {f.index+1} 帧    /    追踪 {len(f.poses)} 人')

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
        self.play.setText('播放')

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
        self.play.setText('暂停')
        self.timer.start()

    def tick(self):
        elapsed = (time.monotonic()-self.start)*1000*float(self.speed.currentText()[:-1])
        index = bisect_right(self.times, self.offset+elapsed)-1
        if index != self.stage.index:
            self.show_frame(index)
        if index == len(self.times)-1:
            self.pause()
            self.play.setText('重播')

    def save(self, board):
        self.pause()
        clip = self.stage.clip
        target = clip.path.stem+('_replay.py' if board else '_review.csv')
        name, _ = QFileDialog.getSaveFileName(self, '导出到本机', str(Path.home()/'Downloads'/target),
                                              'Python (*.py)' if board else 'CSV (*.csv)')
        if not name:
            return
        try:
            path = Path(name)
            if path.suffix.lower() != ('.py' if board else '.csv'):
                raise ValueError('请选择正确的文件扩展名')
            if board:
                start, end = clip.board(path, self.stage.index)
                QMessageBox.information(self, '已导出板端复测脚本',
                    f'{stamp(start)} 至 {stamp(end)}\n\n在板端 IDE 中打开并运行。UART 已关闭。'
                    '片段从空历史开始，结果可能不同。文件包含视频和本地模型，请勿上传或设为启动脚本。')
            else:
                clip.report(path)
                self.footer.setText('已导出检测记录    '+self.footer.fontMetrics().elidedText(
                    path.name, Qt.ElideMiddle, 480))
        except Exception as exc:
            QMessageBox.warning(self, '导出失败', str(exc))

    def closeEvent(self, event):
        self.pause()
        if self.stage.busy:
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
    app.setApplicationName('TapCall')
    app.setStyle('Fusion')
    app.setStyleSheet(STYLE)
    viewer = Viewer(args.home.resolve(), args.device)
    viewer.show()
    if args.file:
        viewer.load(args.file.resolve())
    sys.exit(app.exec())


if __name__ == '__main__':
    main()
