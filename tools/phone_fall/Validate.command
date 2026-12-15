#!/bin/zsh
set -eu
here=${0:A:h}
base=${PHONE_FALL_HOME:-"$here/../../../phone-fall-eval"}
base=${base:a}
if (( $# == 0 )); then
  mkdir -p "$base/capture/inbox"
  set -- "$base"/capture/inbox/*.(zip|ZIP)(N)
fi
if (( $# == 0 )); then
  print '请将实机 ZIP 放在下方文件夹后重试。'
  print '請將實機 ZIP 放入下方資料夾後重試。'
  print 'Place recorder ZIP files from physical phones here and try again.'
  print -r -- "$base/capture/inbox"
  exit 1
fi
python=python3
if [[ -x /opt/anaconda3/bin/python3 ]]; then
  python=/opt/anaconda3/bin/python3
fi
exec "$python" "$here/validate.py" --capture "$@"
