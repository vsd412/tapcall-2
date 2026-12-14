"""Local demo catalog. Only cache observations, never feed labels to detectors."""
from dataclasses import dataclass
from hashlib import sha256
import json
from pathlib import Path
from tempfile import NamedTemporaryFile

# Bump when changing pose extraction or sampling.
FORMAT = 1


@dataclass(frozen=True)
class Example:
    key: str
    path: Path
    source: str
    fall: bool
    number: str

    @property
    def title(self):
        return f"{self.source}   {'摔倒' if self.fall else '日常'} {self.number}"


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
             for name in ('fall_logic', 'temporal_pose', 'motion_review', 'video_review')]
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
