"""Create a local macOS launcher using this Python environment and a code snapshot."""
import argparse
from pathlib import Path
import platform
import plistlib
import shlex
import shutil
import sys

from video_review import DEFAULT_HOME

MODULES = ('review_app', 'video_review', 'video_library', 'review_widgets',
           'fall_logic', 'temporal_pose', 'motion_review',
           'build_rgb_replay', 'build_standalone', 'k230_fall_stand')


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
    arch = platform.machine()
    if arch not in ('arm64', 'x86_64'):
        raise ValueError('Build with the Python installation used on the target Mac')
    info = dict(CFBundleExecutable='review', CFBundlePackageType='APPL',
                CFBundleIdentifier='com.tapcall.video-review', CFBundleVersion='3',
                CFBundleName=app.stem, NSHighResolutionCapable=True,
                LSArchitecturePriority=[arch],
                NSDocumentsFolderUsageDescription='读取你选择的本地视频和导出检测结果。',
                NSDownloadsFolderUsageDescription='读取你选择的本地视频和导出检测结果。')
    (contents/'Info.plist').write_bytes(plistlib.dumps(info))
    launcher = contents/'MacOS/review'
    launcher.write_text(
        '#!/bin/sh\nset -eu\ncd "$(dirname "$0")/../Resources"\n'
        f'exec /usr/bin/arch -{arch} {shlex.quote(sys.executable)} -B review_app.py '
        f'--home {shlex.quote(str(home.resolve()))} "$@"\n')
    launcher.chmod(0o755)
    print(app)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('app', type=Path)
    parser.add_argument('--home', type=Path, default=DEFAULT_HOME)
    args = parser.parse_args()
    build(args.home, args.app)
