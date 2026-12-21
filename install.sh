#!/bin/bash
# Validate tools and start only a ready controller. by codex on 2026.12.21
set -eu
cd -- "$(dirname -- "$0")"
(( EUID == 0 )) || { echo "Run sudo bash install.sh" >&2; exit 1; }
grep -aq '^Raspberry Pi 4 Model B' /proc/device-tree/model || exit 1
if ! command -v gpioset >/dev/null || ! command -v gpioget >/dev/null ||
   ! command -v gpiodetect >/dev/null || ! command -v flock >/dev/null ||
   [[ ! -x /usr/bin/python3 ]]; then
    apt-get install -y gpiod python3 util-linux
fi
/bin/bash x873-power.sh check
operation=install
if [[ -e /usr/local/lib/x873/installed.json ]]; then
    operation=upgrade
fi
if systemctl is-active --quiet x873.service; then
    echo "Save work and stop x873.service before upgrading." >&2
    exit 1
fi
/usr/bin/python3 -I -B manage.py "$operation"
systemctl start x873.service
for ((i=0; i<50; i++)); do
    if [[ -f /run/x873/ready ]] && systemctl is-active --quiet x873.service; then
        systemctl enable x873.service
        echo "X873 v0.2.2 is monitoring GPIO4 and enabled at boot."
        exit 0
    fi
    sleep 0.1
done
systemctl stop x873.service
echo "Monitor not ready. Check journalctl -u x873.service before retrying." >&2
exit 1
