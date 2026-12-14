"""Desktop-only gallery and live diagnostics for local video review."""
from pathlib import Path
from PySide6.QtCore import QPointF, QRect, QSize, Qt
from PySide6.QtGui import QColor, QPainter, QPen, QPixmap, QPolygonF
from PySide6.QtWidgets import (QAbstractItemView, QComboBox, QDialog, QHBoxLayout,
                               QFileDialog, QLabel, QLineEdit, QListWidget, QListWidgetItem, QListView,
                               QMessageBox, QPushButton,
                               QStyle, QStyledItemDelegate, QVBoxLayout, QWidget)

from fall_logic import FallConfig as Limits
from temporal_pose import THRESHOLD
from video_library import (CONFIRMATIONS, LANDING_PATHS, load_playlist, local_video,
                           outcome_counts, results, save_playlist)

MINT, GOLD, CORAL = '#53e0c4', '#ffd288', '#ff887f'
BLUE, PALE = '#86bbf9', '#bacde0'
ROUTES = {'fast': '快速确认', 'normal': '常规确认'}
LANDINGS = {'BODY': '低位持续', 'OCCLUDED': '轨迹中断'}
BADGES = {**ROUTES, 'BODY': '低位确认', 'OCCLUDED': '中断后确认',
          'review': '仅疑似', 'none': '未触发', 'empty': '未追踪'}
FEATURED = {
    'fall-03': '落地后保持低位', 'fall-18': '画面下缘', 'adl-33': '日常对照',
    'fall-05': '快速确认示例', 'A1-Fall-14': '站立后向后跌', 'A1-Fall-03': '从椅子侧跌',
    'A3-Fall-03': '向后跌倒', 'A3-Fall-01': '追踪中断', 'A1-ADL-08': '室内走动',
    'A2-ADL-04': '弯腰练习', 'A4-ADL-06': '俯卧撑', 'fall-14': '漏检复盘',
}


def ink(outcome):
    if outcome in CONFIRMATIONS:
        return CORAL
    return {'review': GOLD, 'none': MINT}.get(outcome, PALE)


def gallery_summary(entries, outcomes):
    counts = outcome_counts(entries, outcomes)
    parts = [f'全片库   {sum(counts.values())} / {len(entries)} 段']
    for fall, title in [(True, '摔倒检出'), (False, '日常误报')]:
        total = sum(n for (label, _), n in counts.items() if label == fall)
        hits = sum(counts[fall, kind] for kind in CONFIRMATIONS)
        if total:
            parts.append(f'{title} {hits}/{total}  ({hits/total:.1%})')
        if fall:
            added = sum(counts[True, kind] for kind in LANDING_PATHS)
            parts.append(f'新增检出 {added}    仅疑似 {counts[True, "review"]}    漏检 {total-hits}')
    return '     |     '.join(parts)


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
        if number:
            badge = QRect(10, 10, 36, 26)
            p.setPen(Qt.NoPen)
            p.setBrush(QColor(MINT))
            p.drawRoundedRect(badge, 7, 7)
            draw_text(p, badge, str(number), '#082522', 14, True, Qt.AlignCenter)
        draw_text(p, QRect(12, 114, 196, 20), entry.title, '#ffffff', 14, True)
        draw_text(p, QRect(12, 135, 112, 20), FEATURED.get(entry.key, entry.key), PALE, 12)
        draw_text(p, QRect(122, 135, 80, 20), BADGES.get(outcome, '待分析'),
                  ink(outcome), 13, True, Qt.AlignRight)
        p.restore()


class Gallery(QDialog):
    def __init__(self, parent, home, entries):
        super().__init__(parent)
        self.home, self.entries = home, entries
        self.numbers = {}
        self.outcomes = results(home, entries)
        self.chosen = None
        self.setWindowTitle('演示片库')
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
        self.group.addItems(['演示精选', '全部视频', '摔倒样本', '日常样本'])
        if self.outcomes:
            self.group.addItems(['新增检出', '全部确认', '原规则确认', '仅疑似', '未触发', '误报与漏检'])
        if not any(e.key in FEATURED for e in entries):
            self.group.setCurrentIndex(1)
        self.source = Menu()
        self.source.addItems(['全部来源', 'URFD', 'GMDCSA24'])
        self.search = QLineEdit()
        self.search.setPlaceholderText('搜索编号或场景，如 03')
        self.search.setClearButtonEnabled(True)
        self.search.setFixedWidth(208)
        self.search.setStyleSheet('background:#172330;border:1px solid #435974;'
                                  'border-radius:8px;padding:9px;')
        for combo in (self.group, self.source):
            row.addWidget(combo)
            combo.setMinimumWidth(134)
            combo.currentIndexChanged.connect(self.refresh)
        row.addWidget(self.search)
        self.search.textChanged.connect(self.search_changed)
        self.listing = QListWidget()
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
            root.addWidget(QLabel(gallery_summary(entries, self.outcomes)))
        self.note = QLabel('单击播放。新增检出指仅通过落地复核确认的摔倒。漏检包含仅疑似和未触发。')
        self.note.setObjectName('minor')
        root.addWidget(self.note)
        self.refresh()

    def search_changed(self, text):
        if text and self.group.currentIndex() == 0:
            self.group.setCurrentIndex(1)
        else:
            self.refresh()

    def refresh(self):
        group = self.group.currentIndex()
        source = self.source.currentIndex()
        query = self.search.text().strip().lower()
        self.listing.clear()
        self.visible = []
        for e in self.entries:
            if source and not e.source.startswith(self.source.currentText()):
                continue
            if query and query not in f"{e.key} {e.title} {FEATURED.get(e.key, '')}".lower():
                continue
            out = self.outcomes.get(e.key)
            hit = out in CONFIRMATIONS
            filters = (e.key in FEATURED, True, e.fall, not e.fall,
                       e.fall and out in LANDING_PATHS, hit, out in ROUTES,
                       out == 'review', out in ('none', 'empty'), bool(out) and e.fall != hit)
            if filters[group]:
                self.visible.append(e)
        if group == 0:
            self.visible.sort(key=lambda e: list(FEATURED).index(e.key))
        for e in self.visible:
            item = QListWidgetItem(e.title)
            item.setToolTip(e.key+'   '+BADGES.get(self.outcomes.get(e.key), '待分析'))
            self.listing.addItem(item)
        self.listing.scrollToTop()
        self.total.setText(f'演示片库    {len(self.visible)} / {len(self.entries)}' if self.visible
                           else '无匹配结果，请切换到全部视频')

    def select(self, item):
        self.chosen = self.visible[self.listing.row(item)]
        self.accept()


class PlaylistEditor(Gallery):
    """Build the rotation separately from the one-click gallery and its filters."""
    def __init__(self, parent, home, entries):
        super().__init__(parent, home, entries)
        self.setWindowTitle('自选轮播')
        self.resize(1050, 700)
        self.listing.itemActivated.disconnect(self.select)
        self.selected, shuffle = load_playlist(home, entries)
        self.had_playlist = (home/'playlist.json').is_file()
        self.note.setText('点缩略图添加或取消。按编号播放，每轮可重新打乱。仅在本机保存选择和文件路径。')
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
        self.clear = action('清空', self.clear_all)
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
        self.up = action('上移', lambda: self.move_item(-1))
        self.down = action('下移', lambda: self.move_item(1))
        self.remove = action('移除', self.remove_item)
        for widget in (self.up, self.down, self.remove):
            edit.addWidget(widget)
        side.addLayout(edit)
        side.addWidget(action('添加本机视频', self.add_files))
        self.mode = Menu()
        self.mode.addItems(['按列表顺序循环', '每轮随机播放'])
        self.mode.setCurrentIndex(int(shuffle))
        side.addWidget(self.mode)
        self.start = action('保存并播放', self.save_selection, True)
        side.addWidget(self.start)
        self.order.currentRowChanged.connect(self.buttons)
        self.update_selection(0)
        if not entries:
            self.listing.hide()
            self.group.hide()
            self.source.hide()
            self.search.hide()
            self.total.setText('自选轮播')
            self.note.setText('可多选 MP4、MOV 或 M4V。仅在本机保存文件路径。')
            self.resize(430, 540)

    def random_order(self):
        return self.mode.currentIndex() == 1

    def buttons(self, i):
        self.up.setEnabled(i > 0)
        self.down.setEnabled(0 <= i < len(self.selected)-1)
        self.remove.setEnabled(i >= 0)
        self.clear.setEnabled(bool(self.selected))
        self.start.setText('保存并播放' if self.selected or not self.had_playlist else '保存空列表')
        self.start.setEnabled(bool(self.selected) or self.had_playlist)

    def update_selection(self, index):
        self.order.clear()
        self.numbers = {}
        for number, entry in enumerate(self.selected, 1):
            self.numbers[entry.key] = number
            item = QListWidgetItem(f'{number:02d}    {entry.title}')
            item.setToolTip(str(entry.path))
            self.order.addItem(item)
        self.count.setText(f'播放列表   {len(self.selected)} 段')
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
        paths, _ = QFileDialog.getOpenFileNames(self, '添加本机视频', str(Path.home()/'Downloads'),
                                                 '视频 (*.mp4 *.mov *.m4v *.MP4 *.MOV *.M4V)')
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
            QMessageBox.warning(self, '无法保存播放列表', str(exc))
            return
        if self.selected:
            self.accept()
        else:
            self.reject()


def explanation(clip, live=False):
    """Explain the first confirmation. Live playback must not reveal later events."""
    event = clip.first_confirmation
    if event and event.landing and not event.rule:
        evidence = ('身体保持低位，运动减弱。' if event.landing == 'BODY'
                    else '轨迹中断，落点趋于稳定。')
        detail = f'落地复核观察了 {event.landing_ms} 毫秒。'
        if not live and clip.outcome in LANDING_PATHS:
            detail = f'观察了 {event.landing_ms} 毫秒，原规则未确认。'
        return f'{event.t/1000:.3f} 秒确认。{evidence}\n{detail}'
    if event:
        route = ROUTES[event.route]
        m = event.metrics
        if not m or (event.route == 'normal' and m.motion_heights_s is None):
            return f'{event.t/1000:.3f} 秒触发{route}，事件来自追踪 {event.event_track}。'
        prefix = f'{event.t/1000:.3f} 秒触发{route}。'
        if event.route == 'fast':
            return (prefix+f'观察 {m.candidate_ms/1000:.3f} 秒，'
                    f'{m.stable_samples} 次低位观察跨越 {m.stable_ms} 毫秒。')
        return prefix+f'观察 {m.candidate_ms/1000:.3f} 秒，关节移动已降至 {m.motion_heights_s:.3f} 身高/秒。'
    last = clip.frames[-1]
    m = last.metrics
    if m and m.candidate_ms is not None:
        start = last.t-m.candidate_ms
        peak = max(f.metrics.stable_ms for f in clip.frames if f.metrics
                   and f.metrics.track_id == m.track_id and f.metrics.candidate_ms is not None
                   and f.t-f.metrics.candidate_ms == start)
        if m.candidate_ms < round(Limits.confirm_sec*1000):
            return (f'常规观察 {m.candidate_ms/1000:.3f} / {Limits.confirm_sec:.3f} 秒，片尾仍在观察。\n'
                    f'快速路径最长稳定 {peak} 毫秒，要求至少 180 毫秒。')
        return '片尾仍在观察。常规路径还要求关节移动足够小，快速路径要求强下落后持续稳定。'
    if clip.events:
        return '仅触发复核提示。点击下方事件，查看该时刻的姿态与运动数据。'
    return ('追踪不足，请检查取景和遮挡。' if sum(bool(f.poses) for f in clip.frames) < len(clip.frames)/2
            else '未发现标记，仍可能漏检。')


HELP = """先判断是否快速下落并进入低位，再观察同一个人。

落地复核
下落后观察至少 320 毫秒。落点附近至少三次出现持续的画面变化，跨度至少 180 毫秒。还需要疑似提示和运动减弱的证据。骨架中断时，关节读数显示为短横线，画面复核仍可继续。仅丢失骨架不会确认摔倒。

常规确认
候选状态持续至少 1.8 秒，关节移动不超过 0.18 身高/秒。

快速确认
候选状态持续至少 0.70 秒，峰值速度至少 0.80 身高/秒，下落至少 0.36 身高，躯干倾角超过 50°。低位中心需在 0.40 秒内有至少 3 次相近观测，跨度至少 180 毫秒。

如何读数
倾角从竖直方向算起。速度和下落幅度取最近 1.8 秒的轨迹，按估算的直立身高换算。关节移动取最近 0.5 秒，越小越稳。稳定跨度可以归零。蓝条表示读数相对参考值的大小，填满一项不代表确认。

黄色提示
姿态、低位或画面运动可触发疑似提示。时序分是各人的最高模型输出，达到 0.80 还需满足姿态与连续性条件。该分数不代表摔倒概率。红色表示原规则或落地复核已确认。"""


class Readings(QWidget):
    """Measurements of the displayed frame. No interpolation of missing poses."""
    def __init__(self):
        super().__init__()
        self.setMinimumHeight(264)
        self.setMaximumHeight(336)
        self.setAccessibleName('逐帧检测指标')
        self.reset()

    def reset(self):
        self.display(None, False)

    def display(self, frame, model):
        m = frame.metrics if frame else None
        elapsed = m.candidate_ms/1000 if m and m.candidate_ms is not None else None
        self.rows = [
            ('下落幅度', m.drop_heights if m else None, Limits.strong_drop, '.2f', '身高'),
            ('峰值速度', m.peak_heights_s if m else None, Limits.strong_velocity, '.2f', '身高/秒'),
            ('躯干倾角', m.torso_deg if m else None, 50, '.1f', '°'),
            ('观察  ·  快 / 常', elapsed, Limits.confirm_sec, '.3f', '秒'),
            ('关节移动', m.motion_heights_s if m else None, Limits.max_stillness, '.3f', '身高/秒'),
            ('快速稳定'+(f'   {m.stable_samples} 次' if m else ''),
             m.stable_ms if m else None, 180, 'd', '毫秒'),
            ('时序分  ·  非概率', frame.score if frame and model and frame.poses else None,
             THRESHOLD, '.2f', ''),
        ]
        if model:
            self.rows.append(('落地复核观察', frame.landing_ms, 320, 'd', '毫秒'))
        self.update()

    def paintEvent(self, event):
        p = QPainter(self)
        p.setRenderHint(QPainter.Antialiasing)
        w = self.width()
        h = self.height()/len(self.rows)
        for i, (name, val, limit, precision, unit) in enumerate(self.rows):
            y = int(i*h)
            amount = format(val, precision) if val is not None else '—'
            ref = f'{limit:.2f}' if precision == '.2f' else str(limit)
            symbol = ('≥', '≥', '>', '≥', '≤', '≥', '≥', '≥')[i]
            if i == 3:
                ref = f'{Limits.strong_confirm_sec:.2f} 或 {Limits.confirm_sec:.2f}'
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
