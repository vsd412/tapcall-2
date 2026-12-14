"""Local demo catalog. Only cache observations, never feed labels to detectors."""
from dataclasses import dataclass
from hashlib import sha256
import json
from pathlib import Path
import random
from tempfile import NamedTemporaryFile

# Bump when changing pose extraction or sampling.
FORMAT = 1

# A short showcase of different rooms and activities. These preferences only
# determine playlist order. Decisions always come from a fresh detector.
DEMO_FALLS = ('fall-03', 'fall-18', 'fall-20', 'A3-Fall-03',
              'A1-Fall-14', 'fall-06', 'A1-Fall-11', 'A1-Fall-12')
DEMO_DAILY = ('adl-33', 'A1-ADL-08', 'A2-ADL-04', 'A1-ADL-02',
              'adl-04', 'A4-ADL-13', 'A3-ADL-13', 'A1-ADL-14')
LANDING_PATHS = ('BODY', 'OCCLUDED')
CONFIRMATIONS = ('normal', 'fast', *LANDING_PATHS)


@dataclass(frozen=True)
class Example:
    key: str
    path: Path
    source: str
    fall: bool
    number: str

    @property
    def title(self):
        if self.local:
            return self.path.name
        return f"{self.source}   {'摔倒' if self.fall else '日常'} {self.number}"

    @property
    def local(self):
        return self.key.startswith('local-')


def local_video(path):
    if not path.is_absolute() or path.suffix.lower() not in ('.mov', '.mp4', '.m4v') or not path.is_file():
        return None
    path = path.resolve()
    key = 'local-'+sha256(bytes(path)).hexdigest()
    return Example(key, path, '本机视频', False, '')


def save_playlist(home, entries, shuffle):
    _save_selection(home/'playlist.json', entries, shuffle=shuffle)


def load_playlist(home, library):
    return _load_selection(home/'playlist.json', library)


def _save_selection(target, entries, **options):
    # Only explicitly saved selections persist, never pixels or predictions.
    clips = [{'path': str(e.path)} if e.local else {'key': e.key} for e in entries]
    atomic_write(target, encode(dict(clips=clips, **options)))


class Stars:
    """Shared by the player and both lists, independent of the rotation order."""
    def __init__(self, home, library):
        self.path = home/'stars.json'
        entries, _ = _load_selection(self.path, library)
        self.items = {e.key: e for e in entries}

    def toggle(self, entry):
        updated = self.items.copy()
        if entry.key in updated:
            del updated[entry.key]
        else:
            updated[entry.key] = entry
        _save_selection(self.path, updated.values())
        self.items = updated


def _load_selection(target, library):
    by_key = {e.key: e for e in library}
    by_path = {e.path: e for e in library}
    try:
        data = json.loads(target.read_text())
        if not isinstance(data, dict) or not isinstance(data.get('clips'), list):
            return [], False
    except (OSError, ValueError):
        return [], False
    choices = {}
    for item in data['clips']:
        if not isinstance(item, dict):
            continue
        try:
            if 'path' in item:
                path = Path(item['path'])
                entry = by_path.get(path) or local_video(path)
            else:
                entry = by_key.get(item.get('key'))
            if entry:
                choices[entry.key] = entry
        except (OSError, TypeError, ValueError):
            continue
    return list(choices.values()), data.get('shuffle') is True


def shuffled_round(entries, last=None):
    order = list(entries)
    random.shuffle(order)
    if len(order) > 1 and order[0] == last:
        index = random.randrange(1, len(order))
        order[0], order[index] = order[index], order[0]
    return order


def discover(home):
    for category in ('fall', 'adl'):
        for path in sorted((home/'clips').glob(category+'-[0-9][0-9]-cam0.mp4')):
            yield Example(path.stem[:-5], path, 'URFD', category == 'fall', path.name.split('-')[1])
    for actor in range(1, 5):
        for category in ('Fall', 'ADL'):
            root = home/'external'/f'Actor {actor}'/category
            for path in sorted(root.glob('[0-9][0-9].mp4')):
                yield Example(f'A{actor}-{category}-{path.stem}', path,
                              f'GMDCSA24  A{actor}', category == 'Fall', path.stem)


def digest(path):
    return sha256(path.read_bytes()).hexdigest()


def signature(home, path, pose_sha):
    sync = home/'clips'/path.name.replace('cam0.mp4', 'data.csv')
    return [FORMAT, pose_sha, digest(path), digest(sync) if sync.suffix == '.csv' and sync.is_file() else '']


def atomic_write(path, data):
    with NamedTemporaryFile(dir=path.parent, delete=False) as out:
        out.write(data)
    Path(out.name).replace(path)


def encode(value):
    return json.dumps(value, separators=(',', ':'), allow_nan=False).encode()


def save_observations(home, entry, pose_sha, frames, thumb):
    root = home/'library'
    root.mkdir(exist_ok=True)
    meta = dict(signature=signature(home, entry.path, pose_sha), frames=frames)
    raw = encode(meta)
    atomic_write(root/(entry.key+'.jpg'), thumb)
    atomic_write(root/(entry.key+'.json'), sha256(raw).hexdigest().encode()+b'\n'+raw)


def observations(home, entry, pose_sha):
    try:
        checksum, raw = (home/'library'/(entry.key+'.json')).read_bytes().split(b'\n', 1)
        if checksum != sha256(raw).hexdigest().encode():
            return None
        meta = json.loads(raw)
        if meta['signature'] == signature(home, entry.path, pose_sha):
            return meta['frames']
    except (OSError, ValueError, KeyError, TypeError):
        pass
    return None


def revision(home):
    files = [Path(__file__).with_name(name+'.py')
             for name in ('fall_logic', 'temporal_pose', 'motion_review', 'landing_evidence',
                          'video_review', 'video_library')]
    files.append(home/'yolov8n-pose.pt')
    for path in (home/'temporal/shadow.json', home/'run2/shadow.json'):
        if path.is_file():
            files.append(path)
            break
    return [FORMAT, *(digest(path) for path in files)]


def file_times(home, entry):
    paths = [entry.path, home/'library'/(entry.key+'.json')]
    if entry.source == 'URFD':
        paths.append(home/'clips'/(entry.key+'-data.csv'))
    return [p.stat().st_mtime_ns if p.is_file() else None for p in paths]


def results(home, entries):
    """Only show prior run badges for an unchanged setup. Playback ignores them."""
    try:
        index = json.loads((home/'library/index.json').read_text())
        if index['revision'] == revision(home):
            return {e.key: row['result'] for e in entries if (row := index['clips'].get(e.key))
                    and row['times'] == file_times(home, e)}
    except (OSError, ValueError, KeyError, TypeError, AttributeError):
        pass
    return {}


def demo_playlist(entries, outcomes):
    """Alternate confirmed falls with unmarked daily clips, even at wraparound."""
    by_key = {entry.key: entry for entry in entries}
    falls = [by_key[k] for k in DEMO_FALLS if k in by_key and by_key[k].fall
             and outcomes.get(k) in CONFIRMATIONS]
    daily = [by_key[k] for k in DEMO_DAILY if k in by_key and not by_key[k].fall
             and outcomes.get(k) == 'none']
    return [entry for pair in zip(falls, daily) for entry in pair]


def demo_matches(entry, clip):
    if entry.fall:
        return any(frame.confirmed for frame in clip.frames)
    return not clip.events and any(frame.poses for frame in clip.frames)


def outcome_counts(entries, outcomes):
    """Count each indexed recording exactly once, independently of gallery filters."""
    from collections import Counter
    return Counter((entry.fall, outcomes[entry.key]) for entry in entries
                   if entry.key in outcomes)
