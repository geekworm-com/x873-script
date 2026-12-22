#!/bin/bash
# Install only the four X873 files on a clean system. by codex on 2026.12.22
set -eu
cd -- "$(dirname -- "$0")"
(( EUID == 0 )) || { echo "Run sudo bash install.sh" >&2; exit 1; }
lib=/usr/local/lib/x873
unit=/etc/systemd/system/x873.service
[[ ! -L $lib ]] || exit 1
for path in "$lib"/{xPWR.sh,xSoft.sh} /usr/local/bin/x873off "$unit"; do
    [[ ! -e $path && ! -L $path ]] || { echo "Already exists: $path" >&2; exit 1; }
    [[ -f ${path##*/} ]] || { echo "Missing ${path##*/}" >&2; exit 1; }
done

grep -aq '^Raspberry Pi 4 Model B' /proc/device-tree/model || { echo "Requires Pi 4B" >&2; exit 1; }
for tool in gpioset gpioget gpiodetect flock; do
    command -v "$tool" >/dev/null && continue
    if command -v apt-get >/dev/null; then
        apt-get install -y gpiod util-linux
        break
    fi
    # Leave the full system upgrade on Manjaro to the user. by codex on 2026.12.22
    if command -v pacman >/dev/null; then
        echo "Missing $tool. Review the system upgrade, then run:" >&2
        echo "sudo pacman -Syu --needed libgpiod util-linux" >&2
    else
        echo "Missing $tool. Install the libgpiod tools and util-linux manually." >&2
    fi
    exit 1
done
# Verify the board and tool syntax before starting the monitor.
gpiodetect | grep -q '^gpiochip0 .*bcm2711' || { echo "Expected BCM2711 gpiochip0" >&2; exit 1; }
for tool in gpioset gpioget; do
    version=$("$tool" --version)
    [[ $version =~ libgpiod\)\ v?2\. ]] || { echo "Requires libgpiod 2.x" >&2; exit 1; }
done
if [[ -f /etc/rc.local ]] && grep -Eiq '^[[:space:]]*([^#[:space:]].*)?x873' /etc/rc.local; then
    echo "Disable the existing X873 startup entry first." >&2
    exit 1
fi
install -Dm 0644 -t "$lib" xPWR.sh xSoft.sh
install -Dm 0755 x873off /usr/local/bin/x873off
install -m 0644 x873.service "$unit"
systemctl daemon-reload
systemctl start x873.service
for ((i=0; i<50; i++)); do
    if [[ -f /run/x873/ready ]] && systemctl is-active --quiet x873.service; then
        systemctl enable x873.service
        echo "X873 is ready."
        exit 0
    fi
    sleep 0.1
done
systemctl stop x873.service
echo "Monitor not ready. Check journalctl -u x873.service" >&2
exit 1
