#!/bin/zsh
set -eu
cd "${0:A:h}"
if [[ -x /opt/anaconda3/bin/python3 ]]; then
  exec /opt/anaconda3/bin/python3 lab.py "$@"
fi
exec python3 lab.py "$@"
