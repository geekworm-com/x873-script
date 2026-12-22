#!/bin/bash
# Check all targets before stopping the service. by codex on 2026.12.22
set -eu
cd -- "$(dirname -- "$0")"
die() { echo "$*" >&2; exit 1; }
(( EUID == 0 )) || die "Run sudo bash uninstall.sh"
[[ $# == 0 || ( $# == 1 && $1 == --force ) ]] || die "Usage: sudo bash uninstall.sh [--force]"
lib=/usr/local/lib/x873
unit=/etc/systemd/system/x873.service
[[ ! -L $lib ]] || die "Refusing symbolic link: $lib"
files=("$lib"/{xPWR.sh,xSoft.sh} /usr/local/bin/x873off "$unit")
for path in "${files[@]}"; do
    [[ -e $path || -L $path ]] || continue
    [[ -f $path && ! -L $path ]] || die "Refusing unsafe path: $path"
    if [[ ${1:-} != --force ]] && ! cmp -s "${path##*/}" "$path"; then
        die "File differs: $path. Back up your edits before using --force."
    fi
done

# A loaded service can still be running after its unit file was deleted.
if [[ -f $unit ]]; then
    systemctl disable --now x873.service
else
    state=$(systemctl show -p ActiveState --value x873.service)
    [[ $state == inactive || $state == failed ]] || systemctl stop x873.service
    link=/etc/systemd/system/multi-user.target.wants/x873.service
    if [[ -L $link && $(readlink "$link") == "$unit" ]]; then rm -- "$link"; fi
fi
rm -f -- "${files[@]}"
if [[ -d $lib ]]; then rmdir --ignore-fail-on-non-empty -- "$lib"; fi
systemctl daemon-reload
echo "X873 removed."
