#!/bin/bash
# Remove only files matching this checkout. by codex on 2026.12.22
set -eu
cd -- "$(dirname -- "$0")"
(( EUID == 0 )) || { echo "Run sudo bash uninstall.sh" >&2; exit 1; }
lib=/usr/local/lib/x873
unit=/etc/systemd/system/x873.service
[[ ! -L $lib ]] || exit 1
files=("$lib"/{xPWR.sh,xSoft.sh,x873-power.sh} /usr/local/bin/x873off "$unit")
for path in "${files[@]}"; do
    [[ -e $path || -L $path ]] || continue
    [[ -f $path && ! -L $path ]] && cmp -s "${path##*/}" "$path" ||
        { echo "Refusing to remove a different file: $path" >&2; exit 1; }
done
if [[ -f $unit ]]; then systemctl disable --now x873.service; fi
rm -f -- "${files[@]}"
systemctl daemon-reload
echo "X873 removed."
