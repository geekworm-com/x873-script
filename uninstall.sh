#!/bin/bash
# Require an installed X873 manifest before touching the service. by codex on 2026.12.21
set -eu
cd -- "$(dirname -- "$0")"
(( EUID == 0 )) || { echo "Run sudo bash uninstall.sh" >&2; exit 1; }
[[ -f /usr/local/lib/x873/installed.json ]] || { echo "No managed installation" >&2; exit 1; }
systemctl stop x873.service
/usr/bin/python3 -I -B manage.py uninstall
