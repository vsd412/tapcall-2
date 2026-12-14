#!/bin/sh
# Optional first-time setup for the arm64 desktop release. Run explicitly.
set -eu
cd "$(dirname "$0")"
work="$HOME/Library/Application Support/TapCall Review"
model="$work/yolov8n-pose.pt"
sha=c6fa93dd1ee4a2c18c900a45c1d864a1c6f7aba75d84f91648a30b7fb641d212
url=https://github.com/ultralytics/assets/releases/download/v8.4.0/yolov8n-pose.pt
py="$work/env/bin/python"

verify_model() {
    actual=$(/usr/bin/shasum -a 256 < "$1")
    if [ "${actual%% *}" != "$sha" ]; then
        echo "模型校验失败。请检查文件来源，现有文件不会被替换。"
        exit 1
    fi
}

if [ "$(uname -m)" != arm64 ]; then
    echo "请使用原生 arm64 终端和 Python 3.13。"
    exit 1
fi
if [ -f "$model" ]; then
    verify_model "$model"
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
if [ ! -e "$model" ]; then
    echo "正在下载并核对姿态模型。"
    tmp=$(mktemp "$work/pose.XXXXXXXX")
    trap 'rm -f "$tmp"' EXIT
    /usr/bin/curl -fLsS --proto '=https' --proto-redir '=https' --retry 2 -o "$tmp" "$url"
    verify_model "$tmp"
    mv -n "$tmp" "$model"
fi
verify_model "$model"
echo "准备完成。请打开 TapCall 摔倒检测.app，拖入本机视频。"
