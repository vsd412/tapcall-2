"""Reproduce the five data-only release archives from the checked development set."""
import argparse
import hashlib
import json
from pathlib import Path
from zipfile import ZipFile, ZipInfo

from video_library import digest, discover, observations
from video_review import Engine

# Aggregate over paths, lengths and SHA-256 digests checked against both publishers.
SOURCES = '054c371d77be26ddacc680fa9313c229ea2771f390430d1b7983d7e22342abcf'
OBSERVATIONS = '56fd5ac4d20131a175529a13c5e64c8b56eeb0eb17d0ec0bdcb418f7a46deb12'
TEMPORAL = 'fa8054b00895d280af600c149ab306f53e87ddc194d7919eed1b2976b83407e1'


def build(home, output):
    entries = list(discover(home))
    engine = Engine(home)
    packs = {'URFD': ['temporal/shadow.json']}
    for i in range(1, 5):
        packs[f'GMDCSA24-A{i}'] = ['external/LICENSE', 'external/README.md']
    for entry in entries:
        names = packs['URFD' if entry.source == 'URFD' else 'GMDCSA24-'+entry.key[:2]]
        names.append(entry.path.relative_to(home).as_posix())
        if entry.source == 'URFD':
            names.append(f'clips/{entry.key}-data.csv')
        names.extend([f'library/{entry.key}.json', f'library/{entry.key}.jpg'])

    files = {name: [(home/name).stat().st_size, digest(home/name)]
             for names in packs.values() for name in names}
    raw = {k: v for k, v in files.items() if k.startswith(('clips/', 'external/'))}
    poses = ''.join(files[f'library/{entry.key}.json'][1] for entry in entries)
    if (len(entries) != 220 or len(raw) != 292
            or hashlib.sha256(json.dumps(raw, sort_keys=True, indent=2).encode()).hexdigest() != SOURCES
            or hashlib.sha256(poses.encode()).hexdigest() != OBSERVATIONS
            or files['temporal/shadow.json'][1] != TEMPORAL):
        raise ValueError('Unexpected source data or model. Review the source and credits before publishing.')

    # Recreate each preview from the verified video. Never publish a user-supplied image.
    import cv2
    for entry in entries:
        if not observations(home, entry, engine.pose_sha):
            raise ValueError(entry.key)
        preview, info = None, {}
        for i, _, img, people, _ in engine.extract(entry.path, 'auto', info, entry=entry):
            if i > info['total']*.4 and preview is not None:
                break
            if preview is None or people:
                preview = img
        ok, thumb = cv2.imencode('.jpg', preview)
        if not ok or thumb.tobytes() != (home/'library'/(entry.key+'.jpg')).read_bytes():
            raise ValueError('Unexpected thumbnail for '+entry.key)

    output.mkdir(parents=True, exist_ok=True)
    notice = Path(__file__).with_name('DATASETS.txt').read_bytes()
    catalog = {}
    for key, names in packs.items():
        target = output/f'{key}.zip'
        with ZipFile(target, 'x') as archive:
            archive.writestr(ZipInfo('DATASETS.txt'), notice)
            for name in sorted(names):
                data = (home/name).read_bytes()
                if hashlib.sha256(data).hexdigest() != files[name][1]:
                    raise ValueError('Changed input '+name)
                archive.writestr(ZipInfo(name), data)
        with target.open('rb') as stream:
            checksum = hashlib.file_digest(stream, 'sha256').hexdigest()
        catalog[target.name] = dict(size=target.stat().st_size, sha256=checksum,
                                    files={n: files[n] for n in sorted(names)})
        print(target.name, checksum, target.stat().st_size, flush=True)
    (output/'library-packs.json').write_text(json.dumps(catalog, indent=1)+'\n', encoding='utf-8')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('home', type=Path)
    parser.add_argument('output', type=Path)
    args = parser.parse_args()
    build(args.home, args.output)
