"""Read-only visualization of the temporal network and the two confirmation paths."""
from bisect import bisect_right

from review_i18n import tr
from PySide6.QtCore import QPointF, QRectF, Qt, Signal
from PySide6.QtGui import QColor, QPainter, QPainterPath, QPen
from PySide6.QtWidgets import QDialog, QFrame, QGridLayout, QHBoxLayout, QLabel, QPushButton, QVBoxLayout, QWidget

from review_widgets import BADGES, CORAL, GOLD, MINT, PALE, draw_text
from temporal_pose import BIN_MS, CHANNELS, HIDDEN, STEPS, THRESHOLD

FEATURES = ('水平位移', '垂直位移', '躯干倾角', '宽高比', '下落幅度', '下落速度', '距今时间', '可见标记')
FEATURE_HELP = (
    '横向移动了多远。按估计身高换算，左右方向都取正值。',
    '身体中心相对当时下降了多少。正值向下，负值向上。',
    '躯干偏离直立的角度除以 90°。接近 1 表示接近水平。',
    '人体框的宽度除以高度后再除以 2。身体横躺时通常较大。',
    '当时轨迹中已观察到的下落距离，按身高换算，上限为 1。',
    '下落峰值速度除以每秒 1.5 个身高，上限为 1。',
    '该次观察距当前帧的时间除以 1.2 秒。越接近现在，数值越小。',
    '1 表示该列有姿态，0 表示缺失。缺失列整列填零，灰格不代表静止。',
)
DIM = '#34495d'
WHITE = '#f2f7fc'
ORANGE = '#ffac68'


def graph_guide(parent):
    dialog = QDialog(parent)
    dialog.setWindowTitle(tr('读图指南'))
    dialog.setFixedWidth(738)
    root = QVBoxLayout(dialog)
    root.setContentsMargins(24, 18, 24, 18)
    root.setSpacing(10)
    title = QLabel(tr('从方格到摔倒判断'))
    title.setObjectName('title')
    root.addWidget(title)
    intro = QLabel(tr('每列代表 150 毫秒，从左到右共 1.2 秒。每列取该时段最后一次有效姿态。'))
    intro.setWordWrap(True)
    root.addWidget(intro)
    grid = QGridLayout()
    grid.setHorizontalSpacing(18)
    grid.setVerticalSpacing(8)
    grid.setColumnStretch(1, 1)
    root.addLayout(grid)
    rows = list(zip(FEATURES, FEATURE_HELP, strict=True))
    rows += [
        ('颜色与连线', '同一行内，颜色越亮表示数值幅度越大。青色为正，橙色为负。连线汇总这一行对下一层的贡献。'),
        ('ReLU × 12', 'H1 到 H12 综合 64 个输入。ReLU 把负值置零。节点亮起表示有响应，每个节点都可能同时用到多个特征。'),
        ('最终判断', 'Sigmoid 将输出压到 0 至 1。1.000 是显示值，不代表 100% 确定。看下方两条判定路径，任一确认即可检出。'),
    ]
    for i, (feature, explanation) in enumerate(rows):
        key = QLabel(tr(feature))
        key.setStyleSheet('color:#56e8c5;background:#143339;font-weight:600;'
                          'padding:5px 8px;border-radius:6px;')
        key.setAlignment(Qt.AlignCenter)
        value = QLabel(tr(explanation))
        value.setWordWrap(True)
        grid.addWidget(key, i, 0)
        grid.addWidget(value, i, 1)
    close = QPushButton(tr('关闭'))
    close.setObjectName('primary')
    close.clicked.connect(dialog.accept)
    root.addWidget(close, alignment=Qt.AlignRight)
    dialog.exec()
    dialog.deleteLater()


def ink(color, alpha):
    value = QColor(color)
    value.setAlphaF(alpha)
    return value


def edge(p, start, end, contribution, scale, focus):
    path = QPainterPath(start)
    dx = (end.x()-start.x())*.46
    path.cubicTo(start+QPointF(dx, 0), end-QPointF(dx, 0), end)
    level = abs(contribution)/scale if scale else 0
    color = MINT if contribution > 0 else ORANGE if contribution < 0 else '#7890aa'
    p.setPen(QPen(ink(color, (.1+.84*level) if focus else .048), .9+2.2*level))
    p.setBrush(Qt.NoBrush)
    p.drawPath(path)


def grouped_inputs(weights, features):
    """Group the eight time bins of a channel for each H, before adding bias."""
    return [[sum(row[j]*features[j] for j in range(k, STEPS*CHANNELS, CHANNELS))
             for row in weights[0]] for k in range(CHANNELS)]


class NetworkGraph(QWidget):
    """Plot actual activations, leaving missing bins and unevaluated frames blank."""
    def __init__(self):
        super().__init__()
        self.setMinimumSize(570, 300)
        self.setMouseTracking(True)
        self.setAccessibleName(tr('时序网络输入、隐藏层和输出'))
        self.reason = ''
        self.inference = self.focus = self.hover = None
        self.targets = []

    def display(self, inference, weights, reason):
        self.inference, self.reason = inference, reason
        if inference:
            self.grouped = grouped_inputs(weights, inference.features)
            self.out = [a*b for a, b in zip(inference.hidden, weights[2])]
            self.bias = weights[1]
        self.update()

    def at(self, pos):
        return next((target for area, target in self.targets if area.contains(pos)), None)

    def mouseMoveEvent(self, event):
        self.hover = self.at(event.position())
        if self.hover and self.hover[0] == 'x':
            self.setToolTip(tr(FEATURE_HELP[self.hover[1]]))
        else:
            self.setToolTip('')
        self.setCursor(Qt.PointingHandCursor if self.hover else Qt.ArrowCursor)
        self.update()

    def mousePressEvent(self, event):
        target = self.at(event.position())
        self.focus = None if self.focus == target else target
        self.update()

    def leaveEvent(self, event):
        self.hover = None
        self.update()

    def paintEvent(self, event):
        p = QPainter(self)
        p.setRenderHint(QPainter.Antialiasing)
        w, h = self.width(), self.height()
        data = self.inference
        select = self.hover or self.focus
        self.targets = []
        first, mid, end = w*.365, w*.60, w*.891
        radius = min(w*.089, 68)
        cell = min(25, (first-82)/STEPS)
        left = first-12-STEPS*cell
        area = h-86
        cy = 32+area/2
        centers = [QPointF(first, 32+(i+.5)*area/CHANNELS) for i in range(CHANNELS)]
        hidden = [QPointF(mid-45, 32+(i+.5)*area/HIDDEN) for i in range(HIDDEN)]
        def text(x, y, width, value, color=PALE, size=13, bold=False, align=Qt.AlignLeft):
            draw_text(p, QRectF(x, y-12, width, 24), value, color, size, bold, align)
        text(0, 12, first+32, tr('输入   8 × 8'), WHITE, 15, True)
        text(mid-65, 12, 130, 'ReLU × 12', WHITE, 15, True, Qt.AlignCenter)
        text(end-62, 12, 124, 'Sigmoid × 1', WHITE, 15, True, Qt.AlignCenter)
        text(left+cell*3.8, 12, cell*4.2, tr('旧 → 新'), PALE, 12, False, Qt.AlignRight)
        peak = max(abs(x) for row in self.grouped for x in row) if data else 0
        out_peak = max(map(abs, self.out)) if data else 0
        for k, a in enumerate(centers):
            for i, b in enumerate(hidden):
                active = not select or (select[1] == i if select[0]=='h' else select[1] == k)
                edge(p, a, b, self.grouped[k][i] if data else 0, peak, active)
        for i, b in enumerate(hidden):
            edge(p, b+QPointF(90, 0), QPointF(end-radius, cy),
                 self.out[i] if data else 0, out_peak, not select or select[0]!='h' or select[1]==i)
        for k, a in enumerate(centers):
            active = select and select[0]=='x' and select[1]==k
            text(0, a.y(), left, tr(FEATURES[k]), WHITE if not active else MINT, 14, True)
            for j in range(STEPS):
                index = j*CHANNELS
                visible = data and data.features[index+7]
                x = data.features[index+k] if visible else 0
                rect = QRectF(left+j*cell, a.y()-cell*.53, cell, cell*1.06)
                self.targets.append((rect, ('x', k, j)))
                p.setPen(QPen(QColor(WHITE), 1.3) if select == ('x', k, j) else Qt.NoPen)
                p.setBrush(ink(MINT if x >= 0 else ORANGE, .14+.85*min(abs(x),1))
                           if visible else QColor('#273749'))
                p.drawRoundedRect(rect.adjusted(1, 1, -1, -1), 3, 3)
            p.setPen(Qt.NoPen)
            p.setBrush(QColor(MINT if data else DIM))
            p.drawEllipse(a, 4, 4)
        for i, b in enumerate(hidden):
            row = QRectF(mid-50, b.y()-area/24, 100, area/12)
            self.targets.append((row, ('h', i)))
            active = select == ('h', i)
            if active:
                p.fillRect(row, QColor('#233c4c'))
            value = data.hidden[i] if data else None
            text(mid-34, b.y(), 35, f'H{i+1}', PALE, 12)
            text(mid-10, b.y(), 45, f'{value:.2f}' if data else '—',
                 WHITE if value else '#849ab2', 14, True, Qt.AlignRight)
            p.setPen(Qt.NoPen)
            for x in (mid-45, mid+45):
                p.setBrush(QColor(MINT if value else DIM))
                p.drawEllipse(QPointF(x, b.y()), 4, 4)
        color = GOLD if data and data.score >= THRESHOLD else MINT if data else PALE
        p.setPen(QPen(QColor(color if data else DIM), 2))
        p.setBrush(QColor('#0d1927'))
        p.drawEllipse(QPointF(end, cy), radius, radius)
        for offset, value, size in [(-18, tr('时序分'), 13), (7, f'{data.score:.3f}' if data else '—', 25)]:
            draw_text(p, QRectF(end-radius, cy+offset-18, radius*2, 36),
                      value, color, size, True, Qt.AlignCenter)
        status = (tr('达到参考值') if data.score >= THRESHOLD else tr('低于参考值')) if data else tr('未计算')
        text(end-65, cy+radius+18, 130, status, color, 14, True, Qt.AlignCenter)
        text(end-65, cy+radius+40, 130, tr('参考值 {0:.2f}', THRESHOLD), PALE, 12, False, Qt.AlignCenter)
        p.setPen(QColor('#2a394b'))
        p.drawLine(0, h-44, w, h-44)
        if not data:
            note = self.reason
        elif select and select[0] == 'h':
            i = select[1]
            note = (tr('H{0}    偏置 {1:+.3f}    激活值 {2:.3f}    对输出的贡献 {3:+.3f}（激活函数前）', i + 1, self.bias[i], data.hidden[i], self.out[i]))
        elif select:
            _, k, j = select
            val = f'{data.features[j*CHANNELS+k]:.3f}' if data.features[j*CHANNELS+7] else tr('缺失，输入填 0')
            note = (tr('{0}    距今 {1}–{2} 毫秒    模型输入 {3}    连线汇总该行 8 格', tr(FEATURES[k]), (STEPS - j - 1) * BIN_MS, (STEPS - j) * BIN_MS, val))
        else:
            note = tr('轨迹 {0}    每格 {1} 毫秒    青线为正贡献，橙线为负贡献    点方格或节点查看数值', data.track, BIN_MS)
        text(0, h-20, w, note, PALE, 13)


class NetworkPanel(QFrame):
    seek = Signal(int)
    guide = Signal()
    read_graph = Signal()

    def __init__(self):
        super().__init__()
        self.setObjectName('card')
        root = QVBoxLayout(self)
        root.setContentsMargins(16, 14, 16, 14)
        root.setSpacing(10)
        top = QHBoxLayout()
        root.addLayout(top)
        self.title = QLabel()
        self.title.setObjectName('section')
        top.addWidget(self.title)
        top.addStretch()
        self.peak = QPushButton(tr('峰值帧'))
        self.peak.clicked.connect(lambda: self.seek.emit(self.peak_ms))
        self.info = QPushButton()
        self.info.clicked.connect(self.guide.emit)
        self.legend = QPushButton()
        self.legend.clicked.connect(self.read_graph.emit)
        for button in (self.peak, self.legend, self.info):
            button.setCursor(Qt.PointingHandCursor)
            button.setFocusPolicy(Qt.NoFocus)
            button.setObjectName('link')
            top.addWidget(button)
        self.pipeline = QLabel()
        self.pipeline.setStyleSheet('background:#142e38;color:#87f2d5;border-radius:9px;padding:10px;')
        self.pipeline.setAlignment(Qt.AlignCenter)
        root.addWidget(self.pipeline)
        self.graph = NetworkGraph()
        root.addWidget(self.graph, 1)
        bottom = QHBoxLayout()
        root.addLayout(bottom)
        self.cells = []
        self.headings = []
        for name in ('姿态规则', '落地复核', '截至当前帧'):
            box = QFrame()
            box.setStyleSheet('QFrame {background:#19293a;border-radius:10px;}')
            column = QVBoxLayout(box)
            column.setSpacing(4)
            key = QLabel()
            self.headings.append((key, name))
            key.setObjectName('minor')
            column.addWidget(key)
            value = QLabel()
            value.setObjectName('section')
            self.cells.append(value)
            column.addWidget(value)
            bottom.addWidget(box, 1)
        self.detail = QLabel()
        self.detail.setWordWrap(True)
        self.detail.setMinimumHeight(40)
        self.detail.setObjectName('minor')
        root.addWidget(self.detail)
        self.retranslate()
        self.clear()

    def retranslate(self):
        self.title.setText(tr('时序神经网络'))
        self.info.setText(tr('判定说明'))
        self.legend.setText(tr('读图指南'))
        self.peak.setText(tr('峰值帧'))
        self.graph.setToolTip('')
        self.graph.setAccessibleName(tr('时序网络输入、隐藏层和输出'))
        for key, name in self.headings:
            key.setText(tr(name))

    def clear(self):
        self.peak.setEnabled(False)
        self.peak.setToolTip('')
        self.pipeline.setText(tr('视频帧   →   姿态网络   →   17 个关节点   →   1.2 秒姿态窗口   →   时序分'))
        self.graph.focus = self.graph.hover = None
        self.graph.display(None, None, tr('播放视频后显示实际模型输入和激活值。'))
        for cell in self.cells:
            cell.setStyleSheet('color:'+PALE)
            cell.setText(tr('等待视频'))
        self.detail.setText(tr('时序分仅辅助筛查。姿态规则可独立确认，落地复核还要结合画面运动。'))

    def prepare(self, clip):
        self.clear()
        self.peaks, self.rules, self.landings = [], [], []
        peak = None
        for f in clip.frames:
            if f.inference and (peak is None or f.score > peak.score):
                peak = f
            self.peaks.append(peak)
            if f.rule:
                self.rules.append(f.t)
            if f.landing:
                self.landings.append(f.t)

    def display(self, clip, index, live, markers):
        f = clip.frames[index]
        peak = self.peaks[index if live else -1]
        self.peak_ms = peak.t if peak else None
        self.peak.setEnabled(peak is not None)
        self.peak.setToolTip(tr('{0:.3f} 秒，时序分 {1:.3f}', peak.t / 1000, peak.score) if peak else tr('暂无时序分'))
        self.peak.setText(tr('已播峰值帧') if live else tr('峰值帧'))
        n = len(f.poses)
        self.pipeline.setText(tr('视频帧   →   姿态网络   →   {0} 人 × 17 关节点   →   1.2 秒窗口   →   时序分', n))
        reason = (tr('本机未加载时序权重，仅使用姿态规则。') if not clip.weights else
                  tr('当前帧没有有效骨架，时序网络未运行。画面运动仍可用于复核。') if not n else
                  tr('需同一人至少 250 毫秒的轨迹，且下落至少 0.14 身高，才计算时序分。'))
        self.graph.display(f.inference, clip.weights, reason)
        rule = bisect_right(self.rules, f.t)
        landed = bisect_right(self.landings, f.t)
        event = clip.first_confirmation
        confirmed = event and event.t <= f.t
        checks = [
            (tr(BADGES[f.route]) if f.rule else tr('已确认') if rule else tr('候选观察中')
             if f.state == 'FALL_CANDIDATE' else tr('未确认'), CORAL if rule else PALE),
            (tr(BADGES[f.landing]) if f.landing else tr('已确认') if landed else
             tr('观察 {0} 毫秒', f.landing_ms) if f.landing_ms is not None else
             tr('未确认') if clip.weights else tr('未启用'), CORAL if landed else PALE),
            (tr('检出摔倒') if confirmed else tr('疑似摔倒') if markers else tr('未触发'),
             CORAL if confirmed else GOLD if markers else MINT)]
        for cell, (value, color) in zip(self.cells, checks):
            cell.setText(value)
            cell.setStyleSheet('color:'+color)
        if f.landing == 'BODY':
            self.detail.setText(tr('观察 {0} 毫秒', f.landing_ms) + '  ·  ' +
                                tr('身体持续处于低位，落点附近运动减弱。'))
        elif f.motion_count is not None:
            if f.lost_ms:
                self.detail.setText(tr('骨架中断 {0} 毫秒，运动从峰值 {1} 格降至 {2} 格。画面变化仅提供间接证据。', f.lost_ms, f.motion_peak, f.motion_count))
            else:
                self.detail.setText(tr('落地观察期间，当前运动 {0} 格，峰值 {1} 格。还需检查落点是否持续变化。', f.motion_count, f.motion_peak))
        elif confirmed:
            self.detail.setText(tr('首次检出 {0:.3f} 秒，{1}。', event.t / 1000, tr(BADGES[event.route or event.landing]))
                                + (tr('骨架已中断，依据落点变化间接判断，建议人工复核。')
                                   if event.landing == 'OCCLUDED' else tr('可在检测回放查看事件和逐帧指标。')))
        else:
            self.detail.setText(tr('时序分不代表摔倒概率。姿态规则可以独立确认，落地复核还要结合画面运动。'))


class ScoreStrip(QWidget):
    """Score history on the video clock. Never interpolate unscored samples."""
    seek = Signal(int)

    def __init__(self):
        super().__init__()
        self.setFixedHeight(82)
        self.setAccessibleName(tr('时序分曲线，空白表示未计算，点击跳到相应时间'))
        self.setCursor(Qt.PointingHandCursor)
        self.clear()

    def clear(self):
        self.points = []
        self.end = self.limit = self.current = 0
        self.update()

    def prepare(self, clip):
        self.end = clip.frames[-1].t
        self.points = [(i, f.t, f.score) for i, f in enumerate(clip.frames) if f.inference]

    def display(self, t, live):
        self.current = t
        self.limit = t if live else self.end
        self.update()

    def mousePressEvent(self, event):
        if not self.end:
            return
        span = self.width()-16
        ms = max(0, min(self.limit, round((event.position().x()-8)*self.end/span)))
        if self.points:
            closest = min((t for _, t, _ in self.points if t <= self.limit),
                          key=lambda t: abs(t-ms), default=ms)
            if abs(closest-ms)*span <= self.end*7:
                ms = closest
        self.seek.emit(ms)

    def paintEvent(self, event):
        p = QPainter(self)
        p.setRenderHint(QPainter.Antialiasing)
        width = self.width()
        draw_text(p, QRectF(8, 0, 95, 21), tr('时序分'), WHITE, 14, True)
        draw_text(p, QRectF(95, 0, width-103, 21), tr('空白为未计算    ·    点击定位'), PALE, 12,
                  align=Qt.AlignRight)
        p.setBrush(QColor('#0a141f'))
        p.setPen(Qt.NoPen)
        p.drawRoundedRect(QRectF(0, 24, width, 58), 8, 8)
        threshold = 74-44*THRESHOLD
        p.setPen(QPen(ink(GOLD, .58), 1, Qt.DashLine))
        p.drawLine(QPointF(8, threshold), QPointF(width-8, threshold))
        if not self.end:
            return
        scale = (width-16)/self.end
        prev, last = None, -2
        for i, t, score in self.points:
            if t > self.limit:
                break
            pos = QPointF(8+t*scale, 74-44*score)
            p.setPen(QPen(QColor(MINT), 2))
            if i == last+1:
                p.drawLine(prev, pos)
            if i != last+1 or score >= THRESHOLD or t == self.current:
                p.setPen(Qt.NoPen)
                p.setBrush(QColor(GOLD if score >= THRESHOLD else MINT))
                radius = 3.7 if t == self.current else 2.2
                p.drawEllipse(pos, radius, radius)
            prev, last = pos, i
        x = 8+self.current*scale
        p.setPen(QPen(QColor(WHITE), 1.25))
        p.drawLine(QPointF(x, 26), QPointF(x, 80))
