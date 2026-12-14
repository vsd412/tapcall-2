"""Desktop-only gallery and live diagnostics for local video review."""
from math import cos, pi, sin
from pathlib import Path
from review_i18n import clip_title, tr
from PySide6.QtCore import QPointF, QRect, QRectF, QSize, Qt
from PySide6.QtGui import QColor, QPainter, QPen, QPixmap, QPolygonF
from PySide6.QtWidgets import (QAbstractItemView, QComboBox, QDialog, QHBoxLayout,
                               QFileDialog, QLabel, QLineEdit, QListWidget, QListWidgetItem, QListView,
                               QMessageBox, QPushButton,
                               QStyle, QStyledItemDelegate, QVBoxLayout, QWidget)

from fall_logic import FallConfig as Limits
from temporal_pose import THRESHOLD
from video_library import (CONFIRMATIONS, LANDING_PATHS, Stars, load_playlist, local_video,
                           outcome_counts, results, save_playlist)

MINT, GOLD, CORAL = '#56e8c5', '#ffd288', '#ff887f'
BLUE, PALE = '#86bbf9', '#bacde0'
ROUTES = {'fast': '快速确认', 'normal': '常规确认'}
LANDINGS = {'BODY': '低位持续', 'OCCLUDED': '轨迹中断'}
BADGES = {**ROUTES, 'BODY': '低位确认', 'OCCLUDED': '中断后确认',
          'review': '仅疑似', 'none': '未触发', 'empty': '未追踪'}
SCENES = {
    'fall-03': '落地后保持低位', 'fall-18': '画面下缘', 'adl-33': '日常对照',
    'fall-05': '快速确认示例', 'A1-Fall-14': '站立后向后跌', 'A1-Fall-03': '从椅子侧跌',
    'A3-Fall-03': '向后跌倒', 'A3-Fall-01': '追踪中断', 'A1-ADL-08': '室内走动',
    'A2-ADL-04': '弯腰练习', 'A4-ADL-06': '俯卧撑', 'fall-14': '漏检复盘',
}


def ink(outcome):
    if outcome in CONFIRMATIONS:
        return CORAL
    return {'review': GOLD, 'none': MINT}.get(outcome, PALE)


REASONS = {
    'fast': '快速下落并明显倾斜，观察至少 0.70 秒，至少 3 次低位稳定。',
    'normal': '持续观察至少 1.8 秒，关节移动已降至阈值以内。',
    'BODY': '仍能看到身体保持低位，落点附近画面变化持续，运动减弱。',
    'OCCLUDED': '下落时丢失骨架，结合落点变化间接判断，建议人工复核。',
    'review': '有可疑信号，未达到任何确认条件。',
    'none': '有人体轨迹，未触发疑似或确认。',
    'empty': '全段无可用人体轨迹。',
}


def gallery_summary(entries, outcomes):
    counts = outcome_counts(entries, outcomes)
    def total(label):
        return sum(n for (fall, _), n in counts.items() if fall == label)

    def hits(label):
        return sum(counts[label, kind] for kind in CONFIRMATIONS)

    def ratio(n, d):
        return f'{n}/{d} ({n/d:.1%})' if d else tr('暂无样本')

    falls, daily = total(True), total(False)
    detected, review = hits(True), counts[True, 'review']
    return [(tr('摔倒检出'), ratio(detected, falls), MINT),
            (tr('仅疑似'), ratio(review, falls), GOLD),
            (tr('漏检'), ratio(falls-detected-review, falls), CORAL),
            (tr('日常误报'), ratio(hits(False), daily), CORAL)]


def paint_star(p, center, active):
    p.save()
    p.translate(center)
    p.setRenderHint(QPainter.Antialiasing)
    p.setPen(QPen(QColor(GOLD if active else '#eff7fc'), 1.7, Qt.SolidLine,
                  Qt.RoundCap, Qt.RoundJoin))
    p.setBrush(QColor(GOLD) if active else Qt.NoBrush)
    polygon = QPolygonF()
    for i in range(10):
        radius = 10 if i % 2 == 0 else 4.8
        polygon.append(QPointF(radius*sin(pi*i/5), -radius*cos(pi*i/5)))
    p.drawPolygon(polygon)
    p.restore()


class StarButton(QPushButton):
    def __init__(self):
        super().__init__()
        self.setFixedSize(32, 32)
        self.setCursor(Qt.PointingHandCursor)
        self.setFocusPolicy(Qt.NoFocus)
        self.update_state(False)

    def update_state(self, active):
        self.starred = active
        self.setToolTip(tr('取消星标') if active else tr('添加星标'))
        self.setAccessibleName(self.toolTip())
        self.update()

    def paintEvent(self, event):
        p = QPainter(self)
        if self.underMouse():
            p.fillRect(self.rect(), QColor('#254155'))
        paint_star(p, QRectF(self.rect()).center(), self.starred)


def toggle_star(parent, stars, entry):
    try:
        stars.toggle(entry)
        return True
    except OSError as exc:
        QMessageBox.warning(parent, tr('无法保存星标'), str(exc))
        return False


def star_rect(rect):
    return QRect(rect.right()-42, rect.top()+12, 32, 32)


class Grid(QListWidget):
    """Consume the star gesture before the list can activate the video."""
    def __init__(self, gallery):
        super().__init__(gallery)
        self.gallery = gallery
        self.pressed_star = None

    def star_at(self, event):
        pos = event.position().toPoint()
        item = self.itemAt(pos)
        if item and star_rect(self.visualItemRect(item)).contains(pos):
            return self.gallery.visible[self.row(item)]

    def mousePressEvent(self, event):
        if event.button() == Qt.LeftButton:
            self.pressed_star = self.star_at(event)
            if self.pressed_star:
                return
        super().mousePressEvent(event)

    mouseDoubleClickEvent = mousePressEvent

    def mouseReleaseEvent(self, event):
        entry, self.pressed_star = self.pressed_star, None
        if entry:
            if self.star_at(event) == entry:
                self.gallery.star(entry)
            return
        super().mouseReleaseEvent(event)

    def keyPressEvent(self, event):
        if event.key() == Qt.Key_S and not event.modifiers() and self.currentRow() >= 0:
            if not event.isAutoRepeat():
                self.gallery.star(self.gallery.visible[self.currentRow()])
            return
        super().keyPressEvent(event)


def draw_text(p, rect, text, color, size, bold=False, align=Qt.AlignLeft):
    font = p.font()
    font.setPixelSize(size)
    font.setBold(bold)
    p.setFont(font)
    p.setPen(QColor(color))
    p.drawText(rect, align | Qt.AlignVCenter, text)


class Menu(QComboBox):
    def paintEvent(self, event):
        super().paintEvent(event)
        p = QPainter(self)
        p.setRenderHint(QPainter.Antialiasing)
        p.setPen(QPen(QColor('#adc1d4'), 1.8))
        p.translate(self.width()-15, self.height()/2)
        p.drawPolyline(QPolygonF([QPointF(-4, -2), QPointF(0, 2), QPointF(4, -2)]))


class Tile(QStyledItemDelegate):
    def __init__(self, gallery):
        super().__init__(gallery)
        self.gallery = gallery

    def sizeHint(self, option, index):
        return QSize(223, 172)

    def paint(self, p, option, index):
        p.save()
        p.setRenderHints(QPainter.Antialiasing | QPainter.SmoothPixmapTransform)
        entry = self.gallery.visible[index.row()]
        outcome = self.gallery.outcomes.get(entry.key)
        r = option.rect.adjusted(4, 4, -4, -4)
        hover = option.state & (QStyle.State_MouseOver | QStyle.State_Selected)
        number = self.gallery.numbers.get(entry.key)
        p.setPen(QColor(MINT if hover or number else '#334456'))
        p.setBrush(QColor('#23394a' if hover else '#172330'))
        p.drawRoundedRect(r, 10, 10)
        p.translate(r.x(), r.y())
        thumb = QPixmap(str(self.gallery.home/'library'/(entry.key+'.jpg')))
        area = QRect(6, 6, r.width()-12, 104)
        p.fillRect(area, QColor('#080f17'))
        if thumb.isNull():
            draw_text(p, area, entry.key, PALE, 14, align=Qt.AlignCenter)
        else:
            h = area.height()
            w = round(thumb.width()*h/thumb.height())
            p.drawPixmap(QRect((r.width()-w)//2, 6, w, h), thumb)
        spot = star_rect(option.rect).translated(-r.topLeft())
        p.setPen(Qt.NoPen)
        p.setBrush(QColor('#d50a111c'))
        p.drawRoundedRect(spot, 9, 9)
        paint_star(p, QRectF(spot).center(), entry.key in self.gallery.stars.items)
        if number:
            badge = QRect(10, 10, 36, 26)
            p.setPen(Qt.NoPen)
            p.setBrush(QColor(MINT))
            p.drawRoundedRect(badge, 7, 7)
            draw_text(p, badge, str(number), '#082522', 14, True, Qt.AlignCenter)
        title = p.fontMetrics().elidedText(clip_title(entry), Qt.ElideMiddle, 186)
        draw_text(p, QRect(12, 114, 196, 20), title, '#ffffff', 14, True)
        draw_text(p, QRect(12, 135, 112, 20), tr(SCENES.get(entry.key, tr('本机视频') if entry.local else entry.key)), PALE, 12)
        draw_text(p, QRect(122, 135, 80, 20), tr(BADGES.get(outcome, tr('本机') if entry.local else tr('待分析'))),
                  ink(outcome), 13, True, Qt.AlignRight)
        p.restore()


class Gallery(QDialog):
    def __init__(self, parent, home, entries):
        super().__init__(parent)
        self.home, self.entries = home, entries
        self.stars = getattr(parent, 'stars', None) or Stars(home, entries)
        self.numbers = {}
        self.outcomes = results(home, entries)
        self.chosen = None
        self.setWindowTitle(tr('演示片库'))
        self.resize(962, 680)
        root = QVBoxLayout(self)
        root.setContentsMargins(18, 14, 18, 14)
        row = QHBoxLayout()
        root.addLayout(row)
        self.total = QLabel()
        self.total.setObjectName('section')
        row.addWidget(self.total)
        row.addStretch()
        self.group = Menu()
        self.group.addItems([tr('全部视频'), tr('星标收藏'), tr('摔倒样本'), tr('日常样本')])
        if self.outcomes:
            self.group.addItems([tr('仅疑似'), tr('未触发'), tr('摔倒漏检'), tr('日常误报')])
        self.source = Menu()
        self.source.addItems([tr('全部来源'), 'URFD', 'GMDCSA24'])
        self.search = QLineEdit()
        self.search.setPlaceholderText(tr('搜索编号或场景，如 03'))
        self.search.setClearButtonEnabled(True)
        self.search.setFixedWidth(208)
        self.search.setStyleSheet('background:#172330;border:1px solid #435974;'
                                  'border-radius:8px;padding:9px;')
        for combo in (self.group, self.source):
            row.addWidget(combo)
            combo.setMinimumWidth(134)
            combo.currentIndexChanged.connect(self.refresh)
        row.addWidget(self.search)
        self.search.textChanged.connect(self.refresh)
        guide = QPushButton(tr('判定说明'))
        guide.setObjectName('link')
        guide.setAutoDefault(False)
        guide.clicked.connect(lambda: show_guide(self))
        row.addWidget(guide)
        self.listing = Grid(self)
        self.listing.setViewMode(QListView.IconMode)
        self.listing.setMovement(QListView.Static)
        self.listing.setResizeMode(QListView.Adjust)
        self.listing.setVerticalScrollMode(QAbstractItemView.ScrollPerPixel)
        self.listing.setUniformItemSizes(True)
        self.listing.setMouseTracking(True)
        self.listing.setItemDelegate(Tile(self))
        self.listing.setCursor(Qt.PointingHandCursor)
        self.listing.itemClicked.connect(self.select)
        self.listing.itemActivated.connect(self.select)
        self.content = QHBoxLayout()
        root.addLayout(self.content, 1)
        self.content.addWidget(self.listing, 1)
        if self.outcomes:
            summary = QHBoxLayout()
            root.addLayout(summary)
            for name, value, color in gallery_summary(entries, self.outcomes):
                metric = QLabel(f'{name}  <b style="color:{color}">{value}</b>')
                metric.setStyleSheet('background:#111d2b;border-radius:8px;padding:10px 6px;')
                metric.setAlignment(Qt.AlignCenter)
                summary.addWidget(metric, 1)
        self.note = QLabel(tr('单击播放，点击星形收藏。统计覆盖全片库已分析视频，漏检仅计无任何标记的摔倒。'))
        self.note.setObjectName('minor')
        root.addWidget(self.note)
        self.refresh()

    def showEvent(self, event):
        super().showEvent(event)
        self.refresh(keep_scroll=True)

    def star(self, entry):
        if toggle_star(self, self.stars, entry):
            if self.group.currentIndex() == 1 or (entry.local and entry.key not in self.stars.items):
                self.refresh(keep_scroll=True)
            else:
                self.listing.viewport().update()

    def refresh(self, *_, keep_scroll=False):
        scroll = self.listing.verticalScrollBar().value() if keep_scroll else 0
        previous = self.listing.currentRow()
        group = self.group.currentIndex()
        source = self.source.currentIndex()
        query = self.search.text().strip().lower()
        self.listing.clear()
        self.visible = []
        local = [e for e in self.stars.items.values() if e.local]
        for e in [*self.entries, *local]:
            if source and not e.source.startswith(self.source.currentText()):
                continue
            if query and query not in f"{e.key} {clip_title(e)} {tr(SCENES.get(e.key, ''))}".lower():
                continue
            out = self.outcomes.get(e.key)
            hit = out in CONFIRMATIONS
            missed = out in ('none', 'empty')
            filters = (True, e.key in self.stars.items, not e.local and e.fall,
                       not e.local and not e.fall, out == 'review', missed,
                       e.fall and missed, not e.fall and hit)
            if filters[group]:
                self.visible.append(e)
        for e in self.visible:
            item = QListWidgetItem(clip_title(e))
            item.setToolTip((tr(REASONS[self.outcomes[e.key]]) if e.key in self.outcomes else clip_title(e))+tr('    S 切换星标'))
            self.listing.addItem(item)
        if keep_scroll and previous >= 0 and self.visible:
            self.listing.setCurrentRow(min(previous, len(self.visible)-1))
        self.listing.verticalScrollBar().setValue(scroll)
        total = len(self.entries)+len(local)
        self.total.setText(tr('演示片库    {0} / {1}', len(self.visible), total) if self.visible else
                           tr('点视频右上角的星形收藏') if group == 1 and not self.stars.items else tr('无匹配结果'))

    def select(self, item):
        self.chosen = self.visible[self.listing.row(item)]
        self.accept()


class PlaylistEditor(Gallery):
    """Build the rotation separately from the one-click gallery and its filters."""
    def __init__(self, parent, home, entries):
        super().__init__(parent, home, entries)
        self.setWindowTitle(tr('自选轮播'))
        self.resize(1050, 700)
        self.listing.itemActivated.disconnect(self.select)
        self.selected, shuffle = load_playlist(home, entries)
        self.had_playlist = (home/'playlist.json').is_file()
        self.note.setText(tr('点缩略图添加或取消轮播，点星形收藏。播放顺序和文件路径仅保存在本机。'))
        self.panel = QWidget()
        self.panel.setFixedWidth(300)
        self.panel.setObjectName('queue')
        self.panel.setStyleSheet('QWidget#queue {background:#172330; border-radius:12px;}')
        self.content.addWidget(self.panel)
        side = QVBoxLayout(self.panel)
        side.setContentsMargins(12, 12, 12, 12)
        side.setSpacing(10)

        def action(title, func, primary=False):
            btn = QPushButton(title)
            btn.setAutoDefault(False)
            btn.setObjectName('primary' if primary else 'button')
            btn.clicked.connect(func)
            btn.setCursor(Qt.PointingHandCursor)
            return btn

        self.count = QLabel()
        self.count.setObjectName('section')
        top = QHBoxLayout()
        top.addWidget(self.count, 1)
        self.clear = action(tr('清空'), self.clear_all)
        self.clear.setObjectName('link')
        top.addWidget(self.clear)
        side.addLayout(top)
        self.order = QListWidget()
        self.order.setTextElideMode(Qt.ElideMiddle)
        self.order.setHorizontalScrollBarPolicy(Qt.ScrollBarAlwaysOff)
        self.order.setStyleSheet('QListWidget::item {padding:8px; margin-bottom:3px;}'
                                 'QListWidget::item:selected {background:#35516b;}')
        side.addWidget(self.order, 1)
        edit = QHBoxLayout()
        self.up = action(tr('上移'), lambda: self.move_item(-1))
        self.down = action(tr('下移'), lambda: self.move_item(1))
        self.remove = action(tr('移除'), self.remove_item)
        for widget in (self.up, self.down, self.remove):
            edit.addWidget(widget)
        side.addLayout(edit)
        side.addWidget(action(tr('添加本机视频'), self.add_files))
        self.mode = Menu()
        self.mode.addItems([tr('按列表顺序循环'), tr('每轮随机播放')])
        self.mode.setCurrentIndex(int(shuffle))
        side.addWidget(self.mode)
        self.start = action(tr('保存并播放'), self.save_selection, True)
        side.addWidget(self.start)
        self.order.currentRowChanged.connect(self.buttons)
        self.update_selection(0)
        if not entries and not self.stars.items:
            self.listing.hide()
            self.group.hide()
            self.source.hide()
            self.search.hide()
            self.total.setText(tr('自选轮播'))
            self.note.setText(tr('可多选 MP4、MOV 或 M4V。仅在本机保存文件路径。'))
            self.resize(430, 540)

    def random_order(self):
        return self.mode.currentIndex() == 1

    def buttons(self, i):
        self.up.setEnabled(i > 0)
        self.down.setEnabled(0 <= i < len(self.selected)-1)
        self.remove.setEnabled(i >= 0)
        self.clear.setEnabled(bool(self.selected))
        self.start.setText(tr('保存并播放') if self.selected or not self.had_playlist else tr('保存空列表'))
        self.start.setEnabled(bool(self.selected) or self.had_playlist)

    def update_selection(self, index):
        self.order.clear()
        self.numbers = {}
        for number, entry in enumerate(self.selected, 1):
            self.numbers[entry.key] = number
            item = QListWidgetItem(f'{number:02d}    {clip_title(entry)}')
            item.setToolTip(str(entry.path))
            self.order.addItem(item)
        self.count.setText(tr('播放列表   {0} 段', len(self.selected)))
        self.order.setCurrentRow(min(index, len(self.selected)-1))
        self.buttons(self.order.currentRow())
        self.listing.viewport().update()

    def select(self, item):
        entry = self.visible[self.listing.row(item)]
        if entry in self.selected:
            index = self.selected.index(entry)
            self.selected.pop(index)
        else:
            index = len(self.selected)
            self.selected.append(entry)
        self.update_selection(index)

    def add_files(self):
        paths, _ = QFileDialog.getOpenFileNames(self, tr('添加本机视频'), str(Path.home()/'Downloads'),
                                                 tr('视频 (*.mp4 *.mov *.m4v *.MP4 *.MOV *.M4V)'))
        known = {e.path: e for e in self.entries}
        for path in paths:
            entry = known.get(Path(path)) or local_video(Path(path))
            if entry and entry not in self.selected:
                self.selected.append(entry)
        self.update_selection(len(self.selected)-1)

    def move_item(self, delta):
        i = self.order.currentRow()
        if i >= 0 and 0 <= i+delta < len(self.selected):
            self.selected.insert(i+delta, self.selected.pop(i))
            self.update_selection(i+delta)

    def remove_item(self):
        i = self.order.currentRow()
        if i >= 0:
            self.selected.pop(i)
            self.update_selection(i)

    def clear_all(self):
        self.selected.clear()
        self.update_selection(-1)

    def save_selection(self):
        try:
            save_playlist(self.home, self.selected, self.random_order())
        except OSError as exc:
            QMessageBox.warning(self, tr('无法保存播放列表'), str(exc))
            return
        if self.selected:
            self.accept()
        else:
            self.reject()


def explanation(clip, live=False):
    """Explain the first confirmation. Live playback must not reveal later events."""
    event = clip.first_confirmation
    if event and event.landing and not event.rule:
        prefix = tr('{0:.3f} 秒 · {1}', event.t / 1000, tr(BADGES[event.landing]))
        if event.landing == 'OCCLUDED':
            evidence = tr('轨迹中断，落点变化提供间接证据，建议复核。')
        else:
            evidence = tr('身体持续处于低位，落点附近运动减弱。')
        detail = tr('原规则未确认') if not live and clip.outcome in LANDING_PATHS else tr('观察 {0} 毫秒', event.landing_ms)
        return f'{prefix} · {detail}\n{evidence}'
    if event:
        route = tr(ROUTES[event.route])
        m = event.metrics
        if not m or (event.route == 'normal' and m.motion_heights_s is None):
            return tr('{0:.3f} 秒触发{1}，事件来自追踪 {2}。', event.t / 1000, route, event.event_track)
        prefix = tr('{0:.3f} 秒触发{1}。', event.t / 1000, route)
        if event.route == 'fast':
            return (prefix+tr('观察 {0:.3f} 秒，{1} 次低位观察跨越 {2} 毫秒。', m.candidate_ms / 1000, m.stable_samples, m.stable_ms))
        return prefix+tr('观察 {0:.3f} 秒，关节移动已降至 {1:.3f} 身高/秒。', m.candidate_ms / 1000, m.motion_heights_s)
    last = clip.frames[-1]
    m = last.metrics
    if m and m.candidate_ms is not None:
        start = last.t-m.candidate_ms
        peak = max(f.metrics.stable_ms for f in clip.frames if f.metrics
                   and f.metrics.track_id == m.track_id and f.metrics.candidate_ms is not None
                   and f.t-f.metrics.candidate_ms == start)
        if m.candidate_ms < round(Limits.confirm_sec*1000):
            return (tr('常规观察 {0:.3f} / {1:.3f} 秒，片尾仍在观察。\n快速路径最长稳定 {2} 毫秒，要求至少 180 毫秒。', m.candidate_ms / 1000, Limits.confirm_sec, peak))
        return tr('片尾仍在观察。常规路径还要求关节移动足够小，快速路径要求强下落后持续稳定。')
    if clip.events:
        return tr('仅触发复核提示。点击下方事件，查看该时刻的姿态与运动数据。')
    return (tr('追踪不足，请检查取景和遮挡。') if sum(bool(f.poses) for f in clip.frames) < len(clip.frames)/2
            else tr('未发现标记，仍可能漏检。'))


def show_guide(parent):
    guide = QDialog(parent)
    guide.setWindowTitle(tr('判定说明'))
    guide.setFixedWidth(660)
    root = QVBoxLayout(guide)
    root.setContentsMargins(22, 20, 22, 18)
    root.setSpacing(10)

    def paragraph(text, role='minor'):
        widget = QLabel(text)
        widget.setObjectName(role)
        widget.setWordWrap(True)
        root.addWidget(widget)

    paragraph(tr('四种确认方式'), 'title')
    paragraph(tr('单段可满足多种条件。片库优先标注姿态规则，回放按时间显示首次确认。'))
    for kind in BADGES:
        if kind == 'review':
            paragraph(tr('其他结果'), 'section')
        row = QHBoxLayout()
        badge = QLabel(tr(BADGES[kind]))
        badge.setStyleSheet(f'background:#19293a;color:{ink(kind)};border-radius:7px;'
                            'font-weight:600;padding:6px;')
        badge.setFixedWidth(108)
        badge.setAlignment(Qt.AlignCenter)
        row.addWidget(badge)
        description = QLabel(tr(REASONS[kind]))
        description.setWordWrap(True)
        row.addWidget(description, 1)
        root.addLayout(row)

    paragraph(tr('怎样读图'), 'section')
    paragraph(tr('落地复核至少观察 320 毫秒，需疑似信号、落点附近至少 3 次持续变化且跨度至少 180 毫秒，并看到运动减弱。仅丢失骨架不会确认摔倒。'))
    paragraph(tr('时序分达到 0.80 后还需满足姿态和连续性条件。青线与橙线分别表示正负贡献，灰格表示缺失。时序分不等于摔倒概率。结果仅供本机回放参考。'))
    close = QPushButton(tr('关闭'))
    close.setObjectName('primary')
    close.clicked.connect(guide.accept)
    root.addWidget(close, alignment=Qt.AlignRight)
    guide.exec()
    guide.deleteLater()


class Readings(QWidget):
    """Measurements of the displayed frame. No interpolation of missing poses."""
    def __init__(self):
        super().__init__()
        self.setMinimumHeight(264)
        self.setMaximumHeight(336)
        self.setAccessibleName(tr('逐帧检测指标'))
        self.reset()

    def reset(self):
        self.display(None, False)

    def display(self, frame, model):
        m = frame.metrics if frame else None
        elapsed = m.candidate_ms/1000 if m and m.candidate_ms is not None else None
        self.motion = bool(frame and frame.motion_count is not None and not frame.poses)
        if self.motion:
            self.frame = frame
            self.update()
            return
        self.rows = [
            (tr('下落幅度'), m.drop_heights if m else None, Limits.strong_drop, '.2f', tr('身高')),
            (tr('峰值速度'), m.peak_heights_s if m else None, Limits.strong_velocity, '.2f', tr('身高/秒')),
            (tr('躯干倾角'), m.torso_deg if m else None, 50, '.1f', '°'),
            (tr('观察  ·  快 / 常'), elapsed, Limits.confirm_sec, '.3f', tr('秒')),
            (tr('关节移动'), m.motion_heights_s if m else None, Limits.max_stillness, '.3f', tr('身高/秒')),
            (tr('快速稳定')+(tr('   {0} 次', m.stable_samples) if m else ''),
             m.stable_ms if m else None, 180, 'd', tr('毫秒')),
            (tr('时序分  ·  非概率'), frame.score if frame and frame.inference else None,
             THRESHOLD, '.2f', ''),
        ]
        if model:
            self.rows.append((tr('落地复核观察'), frame.landing_ms, 320, 'd', tr('毫秒')))
        self.update()

    def paintEvent(self, event):
        p = QPainter(self)
        p.setRenderHint(QPainter.Antialiasing)
        w = self.width()
        if self.motion:
            f = self.frame
            lines = [(tr('骨架中断'), tr('{0} 毫秒', f.lost_ms)),
                     (tr('落地观察'), tr('{0} / 320 毫秒', f.landing_ms)),
                     (tr('运动网格'), '32 × 24'),
                     (tr('运动峰值'), tr('{0} 格', f.motion_peak)),
                     (tr('观察帧运动'), tr('{0} 格', f.motion_count))]
            y = 0
            step = (self.height()-68)//len(lines)
            for name, value in lines:
                draw_text(p, QRect(0, y, 130, step), name, PALE, 14)
                draw_text(p, QRect(130, y, w-130, step), value, '#f2f7fc', 15, True, Qt.AlignRight)
                y += step
                p.setPen(QColor('#2e4256'))
                p.drawLine(0, y, w, y)
            draw_text(p, QRect(0, y+8, w, 24), tr('此帧没有关节读数或时序分。'), GOLD, 14, True)
            draw_text(p, QRect(0, y+32, w, 24), tr('通过下落前的姿态与落点附近的变化复核。'), PALE, 13)
            return
        h = self.height()/len(self.rows)
        for i, (name, val, limit, precision, unit) in enumerate(self.rows):
            y = int(i*h)
            amount = format(val, precision) if val is not None else '—'
            ref = f'{limit:.2f}' if precision == '.2f' else str(limit)
            symbol = ('≥', '≥', '>', '≥', '≤', '≥', '≥', '≥')[i]
            if i == 3:
                ref = tr('{0:.2f} 或 {1:.2f}', Limits.strong_confirm_sec, Limits.confirm_sec)
            text = f'{amount}  /  {symbol} {ref} {unit}'.strip()
            draw_text(p, QRect(0, y, 130, 22), name, PALE, 13)
            draw_text(p, QRect(105, y, w-105, 22), text, '#f2f7fc', 14, True, Qt.AlignRight)
            p.setPen(Qt.NoPen)
            p.setBrush(QColor('#314458'))
            p.drawRoundedRect(0, y+24, w, 4, 2, 2)
            if val:
                p.setBrush(QColor(BLUE))
                p.drawRoundedRect(0, y+24, round(w*min(1, val/limit)), 4, 2, 2)
            if i == 3:
                p.setBrush(QColor('#f2f7fc'))
                p.drawRoundedRect(round(w*Limits.strong_confirm_sec/limit), y+22, 2, 8, 1, 1)
