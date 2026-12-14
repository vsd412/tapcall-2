"""Create a local macOS launcher using this Python environment and a code snapshot."""
import argparse
from pathlib import Path
import platform
import plistlib
import shlex
import shutil
import sys
import tempfile
from zipfile import ZIP_DEFLATED, ZipFile

from video_review import DEFAULT_HOME

MODULES = ('review_app', 'video_review', 'video_library', 'review_widgets', 'review_network', 'review_i18n',
           'script_review',
           'fall_logic', 'temporal_pose', 'motion_review', 'landing_evidence',
           'build_rgb_replay', 'build_standalone', 'k230_fall_stand', 'prepare_library')


def build(home, app):
    if app.suffix != '.app':
        raise ValueError('Choose a new .app path')
    app.mkdir()
    contents = app/'Contents'
    resources = contents/'Resources'
    resources.mkdir(parents=True)
    (contents/'MacOS').mkdir()
    for module in MODULES:
        shutil.copyfile(Path(__file__).with_name(module+'.py'), resources/(module+'.py'))
    for asset in ('vision.svg', 'vision.icns'):
        shutil.copyfile(Path(__file__).with_name(asset), resources/asset)
    arch = platform.machine()
    if arch not in ('arm64', 'x86_64'):
        raise ValueError('Build with the Python installation used on the target Mac')
    info = dict(CFBundleExecutable='review', CFBundlePackageType='APPL',
                CFBundleIdentifier='com.tapcall.video-review', CFBundleVersion='9',
                CFBundleIconFile='vision.icns',
                CFBundleName=app.stem, NSHighResolutionCapable=True,
                LSArchitecturePriority=[arch],
                NSDocumentsFolderUsageDescription='读取你选择的本地视频和导出检测结果。',
                NSDownloadsFolderUsageDescription='读取你选择的本地视频和导出检测结果。')
    (contents/'Info.plist').write_bytes(plistlib.dumps(info))
    launcher = contents/'MacOS/review'
    header = '#!/bin/sh\nset -eu\ncd "$(dirname "$0")/../Resources"\n'
    if home is None:
        shutil.copyfile(Path(__file__).with_name('viewer-install.txt'), resources/'INSTALL.txt')
        header += ('work="$HOME/Library/Application Support/TapCall Review"\n'
                   'py="$work/env/bin/python"\n'
                   'if [ ! -x "$py" ] || [ ! -f "$work/yolov8n-pose.pt" ]; then\n'
                   '  exec /usr/bin/open -t "$PWD/INSTALL.txt"\n'
                   'fi\n')
    else:
        header += f'work={shlex.quote(str(home.resolve()))}\npy={shlex.quote(sys.executable)}\n'
    launcher.write_text(header + f'exec /usr/bin/arch -{arch} "$py" -B review_app.py --home "$work" "$@"\n')
    launcher.chmod(0o755)


def package(archive):
    """Assemble only the reviewed files in a fresh directory, never the local environment."""
    if archive.suffix != '.zip':
        raise ValueError('Choose a new .zip path')
    with tempfile.TemporaryDirectory() as tmp:
        folder = Path(tmp)/'TapCall Review'
        folder.mkdir()
        build(None, folder/'TapCall 摔倒检测.app')
        for source, name in (('viewer-install.txt', 'INSTALL.txt'),
                             ('setup_viewer.sh', 'Setup.command'),
                             ('review-requirements.txt', 'review-requirements.txt')):
            shutil.copyfile(Path(__file__).with_name(source), folder/name)
        (folder/'Setup.command').chmod(0o755)
        with ZipFile(archive, 'x', compression=ZIP_DEFLATED) as out:
            for path in sorted(folder.rglob('*')):
                if path.is_file():
                    out.write(path, path.relative_to(tmp))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('output', type=Path, help='New local .app or distributable macOS .zip')
    parser.add_argument('--home', type=Path, help='Override the data directory for a local .app')
    args = parser.parse_args()
    if args.output.suffix == '.zip':
        if args.home:
            parser.error('A release archive always uses the current Mac user at launch')
        package(args.output)
    else:
        build(args.home or DEFAULT_HOME, args.output)
    print(args.output)
