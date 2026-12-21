#!/bin/bash
# Use the same file checks and rollback for upgrades and removal. by codex on 2026.12.22
set -euo pipefail
source "$(dirname -- "$0")/uninstall.sh"

grep -aq '^Raspberry Pi 4 Model B' /proc/device-tree/model || die "Requires a Raspberry Pi 4 Model B"
for tool in gpioset gpioget gpiodetect flock; do
    if ! command -v "$tool" >/dev/null; then apt-get install -y gpiod util-linux; break; fi
done
/bin/bash x873-power.sh check
verify_installation

case "$(systemctl is-active "$unit" || true)" in
    inactive|failed|unknown) ;;
    *) die "Save work and stop x873.service before upgrading" ;;
esac
if [[ -f /etc/rc.local ]] && grep -Eiq '^[[:space:]]*([^#[:space:]].*)?x873' /etc/rc.local; then
    die "Review legacy X873 entries in /etc/rc.local"
fi
for name in "${files[@]}"; do
    path=${dest[$name]}
    [[ -f $name && ! -L $name ]] || die "Missing or linked source: $name"
    [[ ${managed[$name]+yes} || ( ! -e $path && ! -L $path && ! -L ${path%/*} ) ]] ||
        die "Refusing to replace unmanaged file: $path"
    managed[$name]=$path
done

snapshot
mkdir -p -- "$lib" /usr/local/bin
entries=()
for name in "${files[@]}"; do
    mode=0644
    if [[ $name == x873off ]]; then mode=0755; fi
    install -m "$mode" -- "$name" "${dest[$name]}"
    hash=$(sha256sum -- "${dest[$name]}")
    entries+=("\"$name\": \"${hash%% *}\"")
done
for name in "${legacy[@]}"; do
    if [[ ${managed[$name]+yes} ]]; then rm -- "${managed[$name]}"; fi
done
(IFS=,; printf '{%s}\n' "${entries[*]}") > "$backup/new.json"
install -m 0644 -- "$backup/new.json" "$manifest"
systemctl daemon-reload
started=1
systemctl start "$unit"
for ((i=0; i<50; i++)); do
    if [[ -f /run/x873/ready ]] && systemctl is-active --quiet "$unit"; then
        systemctl enable "$unit"
        echo "X873 is monitoring GPIO4 and enabled at boot."
        exit 0
    fi
    sleep 0.1
done
die "Monitor not ready. Check journalctl -u x873.service"
