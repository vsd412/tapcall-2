#!/bin/sh
# Optional first-time setup for the arm64 desktop release. Run explicitly.
set -eu
cd "$(dirname "$0")"
work="$HOME/Library/Application Support/TapCall Review"
py="$work/env/bin/python"
resources="TapCall 摔倒检测.app/Contents/Resources"
if [ ! -f "$resources/install_library.py" ]; then
    resources=.
fi
if [ ! -f "$resources/install_library.py" ]; then
    echo "Keep the extracted app and Setup.command together. 请将安装文件和应用放在同一目录。"
    exit 1
fi
if [ "$(uname -m)" != arm64 ]; then
    echo "请使用原生 arm64 终端和 Python 3.13。"
    exit 1
fi
if [ -e "$work/env" ] && [ ! -x "$py" ]; then
    echo "已有环境不完整。请按 INSTALL.txt 检查，安装程序已停止。"
    exit 1
fi
if [ ! -x "$py" ]; then
    export PATH="/Library/Frameworks/Python.framework/Versions/3.13/bin:/opt/homebrew/bin:$PATH"
    if ! command -v python3.13 >/dev/null || ! python3.13 -c 'import platform; assert platform.machine() == "arm64"'; then
        echo "需要先安装原生 arm64 Python 3.13。"
        exit 1
    fi
    mkdir -p "$work"
    python3.13 -m venv "$work/env"
fi

# Use the system root certificates if the interpreter has no default bundle.
if [ -z "${PIP_CERT:-}" ] && [ -z "${REQUESTS_CA_BUNDLE:-}" ] && [ -r /etc/ssl/cert.pem ] &&
    "$py" -B -c 'import ssl, sys; sys.exit(ssl.get_default_verify_paths().cafile is not None)'; then
    export PIP_CERT=/etc/ssl/cert.pem
fi

# Install the tested versions only in the dedicated environment.
if ! "$py" -B - <<'PY'
from importlib.metadata import version, PackageNotFoundError
from pathlib import Path
import sys
for line in Path('review-requirements.txt').read_text().splitlines():
    if '==' in line:
        name, wanted = line.split('==')
        try:
            if version(name) != wanted:
                sys.exit(1)
        except PackageNotFoundError:
            sys.exit(1)
PY
then
    echo "将在应用专用环境中安装依赖。"
    "$py" -m pip install --disable-pip-version-check -r review-requirements.txt
fi
"$py" -m pip check
"$py" -B "$resources/install_library.py" --home "$work" "$@"
echo "Open TapCall 摔倒检测.app / 请打开应用 / 請開啟應用"
