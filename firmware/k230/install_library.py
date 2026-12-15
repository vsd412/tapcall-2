"""Install the full academic replay library once. The player never calls this module."""
import argparse
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import zipfile

from video_library import atomic_write, discover, results

ROOT = Path(__file__).resolve().parent
RELEASE = 'https://github.com/vsd412/tapcall-2/releases/download/review-mac-v1.0.0-beta.3/'
POSE_URL = 'https://github.com/ultralytics/assets/releases/download/v8.4.0/yolov8n-pose.pt'
POSE_SHA = 'c6fa93dd1ee4a2c18c900a45c1d864a1c6f7aba75d84f91648a30b7fb641d212'


def checksum(path):
    with path.open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()


def fetch(url, target, size, expected):
    curl = 'curl.exe' if sys.platform == 'win32' else '/usr/bin/curl'
    # Follow GitHub's signed asset redirects over HTTPS. An interrupted transfer
    # never becomes a model or a video that the player could open.
    subprocess.run([curl, '-q', '-fL', '--progress-bar', '--proto', '=https',
                    '--proto-redir', '=https', '--connect-timeout', '30', '--retry', '3',
                    '--speed-limit', '1024', '--speed-time', '60', '--max-filesize', str(size),
                    '-o', str(target), url], check=True)
    verify(target, size, expected)


def verify(path, size, sha):
    if path.stat().st_size != size or checksum(path) != sha:
        raise ValueError(f'File differs from the release. No replacement made. Check {path}')


def ensure_pose(home):
    pose = home/'yolov8n-pose.pt'
    if pose.exists():
        verify(pose, 6832633, POSE_SHA)
        return
    print('Downloading the pose model / 下载姿态模型 / 下載姿態模型', flush=True)
    with tempfile.TemporaryDirectory(dir=home) as folder:
        tmp = Path(folder)/pose.name
        fetch(POSE_URL, tmp, 6832633, POSE_SHA)
        if pose.exists():
            verify(pose, 6832633, POSE_SHA)
        else:
            tmp.replace(pose)


def destination(home, name):
    # Only manifest paths are extracted. Reject absolute, sibling and linked targets.
    if '\\' in name or ':' in name or any(s in ('', '.', '..') for s in name.split('/')):
        raise ValueError(f'Invalid library path {name}')
    path = home/name
    if path.resolve() != path:
        raise ValueError(f'Linked library path {path}')
    return path


def missing_files(home, record):
    missing = []
    for name, (size, sha) in record['files'].items():
        path = destination(home, name)
        if path.exists():
            verify(path, size, sha)
        else:
            missing.append(name)
    return missing


def install_pack(home, name, record, missing, local):
    if not missing:
        return
    if Path(name).name != name or not name.endswith('.zip') or '\\' in name or ':' in name:
        raise ValueError('Invalid pack name')
    with tempfile.TemporaryDirectory(dir=home) as tmp:
        path = local/name
        if path.is_file():
            verify(path, record['size'], record['sha256'])
        else:
            path = Path(tmp)/'download.zip'
            fetch(RELEASE+name, path, record['size'], record['sha256'])
        with zipfile.ZipFile(path) as src:
            if (len(src.namelist()) != len(record['files'])+1 or
                    set(src.namelist()) != set(record['files']) | {'DATASETS.txt'}):
                raise ValueError(f'Unexpected contents of {name}')
            for item in missing:
                size, sha = record['files'][item]
                if src.getinfo(item).file_size != size:
                    raise ValueError(item)
                content = src.read(item)
                if hashlib.sha256(content).hexdigest() != sha:
                    raise ValueError(item)
                target = destination(home, item)
                target.parent.mkdir(parents=True, exist_ok=True)
                if target.exists():
                    verify(target, size, sha)
                else:
                    atomic_write(target, content)


def install(home, local):
    from prepare_library import prepare
    catalog = json.loads((ROOT/'library-packs.json').read_text(encoding='utf-8'))
    todo = {name: missing_files(home, record) for name, record in catalog.items()}
    required = sum(catalog[key]['files'][item][0] for key in todo for item in todo[key])
    reserve = max([rec['size'] for k, rec in catalog.items() if todo[k]]+[0])
    if shutil.disk_usage(home).free < required+reserve+100_000_000:
        raise ValueError('Free up space on the installation drive and retry.')
    notice = destination(home, 'DATASETS.txt')
    credits = (ROOT/'DATASETS.txt').read_bytes()
    if notice.exists() and notice.read_bytes() != credits:
        raise ValueError(f'Keep existing credits and check {notice}')
    if not notice.exists():
        atomic_write(notice, credits)
    for i, (name, record) in enumerate(catalog.items(), 1):
        print(f'[{i}/{len(catalog)}] {name}   {len(todo[name])} files to install', flush=True)
        install_pack(home, name, record, todo[name], local)
    entries = list(discover(home))
    if any(todo.values()) or len(results(home, entries)) != len(entries):
        print('Checking all clips / 正在复核片库 / 正在覆核片庫', flush=True)
        prepare(home)
    if len(entries) < 220 or len(results(home, entries)) != len(entries):
        raise ValueError('Incomplete index. Close the player and run Setup again.')
    print(f'{len(entries)} clips ready / 片库已就绪 / 片庫已就緒')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--home', type=Path, required=True)
    parser.add_argument('--packs', type=Path, default=Path.cwd(), help='Optional offline data archives')
    parser.add_argument('--library', choices=('ask', 'full', 'skip'), default='ask')
    args = parser.parse_args()
    home = args.home.expanduser().resolve()
    home.mkdir(parents=True, exist_ok=True)
    mode = args.library
    if mode == 'ask':
        print('Full library / 完整片库 / 完整片庫   220 videos   ~1.11 GB')
        print('Non-commercial academic use / 非商业学术用途 / 非商業學術用途')
        print('URFD · CC BY-NC-SA 4.0   +   GMDCSA24 · CC BY 4.0   /   DATASETS.txt')
        answer = input('Download and install all clips? 安装全部？安裝全部？ [Y/n] ').strip().lower()
        mode = 'full' if answer in ('', 'y', 'yes') else 'skip'
    ensure_pose(home)
    if mode == 'full':
        install(home, args.packs.resolve())
    print('Ready / 安装完成 / 安裝完成')


if __name__ == '__main__':
    try:
        main()
    except (OSError, ValueError, zipfile.BadZipFile, subprocess.CalledProcessError, EOFError) as exc:
        print(f'Setup stopped. Check the error and rerun Setup. 已停止，可重新运行。可重新執行。\n{exc}',
              file=sys.stderr)
        sys.exit(1)
