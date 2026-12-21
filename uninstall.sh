#!/bin/bash
# Verify the installed files before removal or replacement. by codex on 2026.12.22
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")"
lib=/usr/local/lib/x873
unit=x873.service
manifest=$lib/installed.json
files=(xPWR.sh xSoft.sh x873-power.sh x873off "$unit")
declare -A dest=([x873off]=/usr/local/bin/x873off [x873.service]=/etc/systemd/system/x873.service)
legacy=(x873.py LICENSE.shared bookworm/xPWR.sh bookworm/xSoft.sh)
for name in xPWR.sh xSoft.sh x873-power.sh "${legacy[@]}"; do dest[$name]=$lib/$name; done
declare -A managed=([installed.json]=$manifest)
enabled=0
started=0

die() { echo "$*" >&2; exit 1; }
(( EUID == 0 )) || die "Run with sudo"

# Accept only known files from the flat checksum map used since v0.1.0.
verify_installation() {
    local json entry name path hash
    local pattern='^ *"([A-Za-z0-9./_-]+)" *: *"([a-f0-9]{64})" *$'
    local -a entries
    exec 9>/run/x873-install.lock
    flock -n 9 || die "Another X873 deployment is in progress"
    [[ ! -L $lib && ! -L $manifest ]] || die "Linked X873 installation"
    [[ -e $manifest ]] || return 0
    [[ -f $manifest ]] || die "Invalid X873 manifest"
    json=$(< "$manifest")
    [[ $json == \{*\} && $json != *$'\n'* && $json != *,\} ]] || die "Invalid X873 manifest"
    IFS=, read -ra entries <<< "${json:1:-1}"
    for entry in "${entries[@]}"; do
        [[ $entry =~ $pattern ]] || die "Invalid X873 entry"
        name=${BASH_REMATCH[1]}
        hash=${BASH_REMATCH[2]}
        path=${dest[$name]:-}
        [[ -f $path && ! -L $path && ! -L ${path%/*} && ! ${managed[$name]+yes} ]] ||
            die "Unknown, missing, linked or duplicate file: $name"
        [[ $(sha256sum -- "$path") == "$hash "* ]] || die "Local changes: $path"
        managed[$name]=$path
    done
    [[ ${managed[x873off]+yes} && ${managed[x873.service]+yes} &&
       ( ${managed[x873-power.sh]+yes} || ${managed[x873.py]+yes} ) &&
       ${managed[xPWR.sh]+yes} == "${managed[xSoft.sh]+yes}" ]] || die "Incomplete X873 manifest"
}

# Restore only the verified paths on failure. Leave the service stopped.
finish() {
    local status=$? name saved failed=0
    trap - EXIT HUP INT TERM
    set +e
    if (( status )); then
        echo "Restoring previous X873 files and boot settings" >&2
        if (( started )); then systemctl stop "$unit" || failed=1; fi
        if (( !enabled )) && systemctl is-enabled --quiet "$unit"; then
            systemctl disable "$unit" || failed=1
        fi
        for name in "${!managed[@]}"; do
            saved="$backup/${name//\//_}"
            if [[ -f $saved ]]; then
                cp -p -- "$saved" "${managed[$name]}" || failed=1
            else
                rm -f -- "${managed[$name]}" || failed=1
            fi
        done
        systemctl daemon-reload || failed=1
        if (( enabled )); then systemctl enable "$unit" || failed=1; fi
    fi
    if (( failed )); then
        echo "Rollback incomplete. Backups retained at $backup" >&2
    else
        rm -f -- "$backup"/*
        rmdir -- "$backup"
    fi
    exit "$status"
}

snapshot() {
    local name
    if systemctl is-enabled --quiet "$unit"; then
        [[ -f $manifest ]] || die "Unmanaged X873 service already enabled"
        enabled=1
    fi
    backup=$(mktemp -d /run/x873-install.XXXXXXXX)
    for name in "${!managed[@]}"; do
        if [[ -f ${managed[$name]} ]]; then cp -p -- "${managed[$name]}" "$backup/${name//\//_}"; fi
    done
    trap finish EXIT
    trap 'exit 1' HUP INT TERM
}

# Sourcing this file defines the shared checks without uninstalling anything.
if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    verify_installation
    [[ -f $manifest ]] || die "No managed X873 installation"
    systemctl stop "$unit"
    snapshot
    systemctl disable "$unit"
    rm -- "${managed[@]}"
    systemctl daemon-reload
    echo "X873 removed."
fi
