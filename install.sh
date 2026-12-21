#!/bin/bash
# Share verified installation and rollback with uninstall.sh. by codex on 2026.12.22
set -euo pipefail
export LC_ALL=C
cd -- "$(dirname -- "${BASH_SOURCE[0]}")"
lib=/usr/local/lib/x873
unit=x873.service
manifest=$lib/installed.json
files=(xPWR.sh xSoft.sh x873-power.sh x873off "$unit")
declare -A paths=() tracked=()
backup=
changed=0
started=0
enabled=0

die() { echo "$*" >&2; exit 1; }

# Manifest data must never determine arbitrary installation paths.
destination() {
    case "$1" in
        x873off) echo /usr/local/bin/x873off ;;
        x873.service) echo /etc/systemd/system/x873.service ;;
        xPWR.sh|xSoft.sh|x873-power.sh|x873.py|LICENSE.shared|bookworm/xPWR.sh|bookworm/xSoft.sh)
            echo "$lib/$1" ;;
        *) die "Unknown X873 file: $1" ;;
    esac
}

digest() {
    local result
    result=$(sha256sum -- "$1") || return 1
    echo "${result%% *}"
}

# Read the flat name-to-SHA256 map written by earlier releases. Never source it.
load_manifest() {
    local json entry name hash path
    local pattern='^[[:space:]]*"([A-Za-z0-9./_-]+)"[[:space:]]*:[[:space:]]*"([a-f0-9]{64})"[[:space:]]*$'
    local -a entries
    json=$(< "$manifest")
    [[ $json == \{*\} && $json != *$'\n'* && $json != *,\} ]] || die "Invalid X873 manifest"
    IFS=, read -ra entries <<< "${json:1:-1}"
    for entry in "${entries[@]}"; do
        [[ $entry =~ $pattern ]] || die "Invalid X873 manifest entry"
        name=${BASH_REMATCH[1]}
        hash=${BASH_REMATCH[2]}
        path=$(destination "$name")
        [[ ! ${tracked[$name]+yes} && -f $path && ! -L $path && ! -L ${path%/*} ]] ||
            die "Duplicate, missing or linked file: $path"
        [[ $(digest "$path") == "$hash" ]] || die "Local changes detected: $path"
        tracked[$name]=1
        paths[$name]=$path
    done
    [[ ${tracked[x873off]+yes} && ${tracked[x873.service]+yes} ]] || die "Incomplete X873 manifest"
    [[ ${tracked[x873-power.sh]+yes} || ${tracked[x873.py]+yes} ]] || die "Missing controller entry"
    if [[ ${tracked[xPWR.sh]+yes} != "${tracked[xSoft.sh]+yes}" ]]; then die "Incomplete shared scripts"; fi
}

preflight() {
    local name path
    [[ ! -L $lib && ! -L $manifest ]] || die "Refusing a linked X873 installation"
    if [[ -e $manifest ]]; then
        [[ -f $manifest ]] || die "Invalid manifest path"
        load_manifest
    elif [[ $operation == uninstall ]]; then
        die "No managed X873 installation"
    fi
    paths[installed.json]=$manifest
    if [[ $operation == uninstall ]]; then return; fi
    if [[ -f /etc/rc.local ]] && grep -Eiq '^[[:space:]]*[^#[:space:]].*x873|^[[:space:]]*x873' /etc/rc.local; then
        die "Review legacy X873 entries in /etc/rc.local"
    fi
    for name in "${files[@]}"; do
        [[ -f $name && ! -L $name ]] || die "Missing or linked source: $name"
        path=$(destination "$name")
        if [[ ! ${tracked[$name]+yes} && ( -e $path || -L $path || -L ${path%/*} ) ]]; then
            die "Refusing to replace unmanaged file: $path"
        fi
        paths[$name]=$path
    done
}

write_files() {
    local name path mode hash separator=
    mkdir -p -- "$lib" /usr/local/bin
    printf '{' > "$backup/new.json"
    for name in "${files[@]}"; do
        path=${paths[$name]}
        mode=0644
        if [[ $name == x873off ]]; then mode=0755; fi
        install -m "$mode" -- "$name" "$path"
        hash=$(digest "$path")
        printf '%s"%s": "%s"' "$separator" "$name" "$hash" >> "$backup/new.json"
        separator=', '
    done
    printf '}\n' >> "$backup/new.json"
    for name in x873.py LICENSE.shared bookworm/xPWR.sh bookworm/xSoft.sh; do
        if [[ ${tracked[$name]+yes} ]]; then rm -- "${paths[$name]}"; fi
    done
    install -m 0644 -- "$backup/new.json" "$manifest"
}

finish() {
    local status=$? name saved failed=0
    trap - EXIT HUP INT TERM
    set +e
    if (( changed && status != 0 )); then
        echo "Restoring previous X873 files and boot settings" >&2
        if (( started )); then systemctl stop "$unit" || failed=1; fi
        if (( !enabled )) && systemctl is-enabled --quiet "$unit"; then
            systemctl disable "$unit" || failed=1
        fi
        for name in "${!paths[@]}"; do
            saved="$backup/${name//\//_}"
            if [[ -f $saved ]]; then
                cp -p -- "$saved" "${paths[$name]}" || failed=1
            else
                rm -f -- "${paths[$name]}" || failed=1
            fi
        done
        systemctl daemon-reload || failed=1
        if (( enabled )); then systemctl enable "$unit" || failed=1; fi
        echo "Check service status before restarting manually." >&2
    fi
    if (( failed )); then
        echo "Rollback incomplete. Backups retained at $backup" >&2
    elif [[ -n $backup ]]; then
        rm -f -- "$backup"/*
        rmdir -- "$backup"
    fi
    exit "$status"
}

deploy() {
    local name path state
    operation=$1
    [[ $operation == install || $operation == uninstall ]] || die "Unknown deployment action"
    (( EUID == 0 )) || die "Run with sudo"
    if [[ $operation == install ]]; then
        grep -aq '^Raspberry Pi 4 Model B' /proc/device-tree/model || die "Requires a Raspberry Pi 4 Model B"
        if ! command -v gpioset >/dev/null || ! command -v gpioget >/dev/null ||
           ! command -v gpiodetect >/dev/null || ! command -v flock >/dev/null; then
            apt-get install -y gpiod util-linux
        fi
        /bin/bash x873-power.sh check
    fi
    exec 9>/run/x873-install.lock
    flock -n 9 || die "Another X873 deployment is in progress"
    preflight
    state=$(systemctl is-active "$unit" || true)
    if [[ $operation == install && $state != inactive && $state != failed && $state != unknown ]]; then
        die "Save work and stop x873.service before upgrading"
    fi
    if systemctl is-enabled --quiet "$unit"; then
        [[ -f $manifest ]] || die "Unmanaged X873 service already enabled"
        enabled=1
    fi
    backup=$(mktemp -d /run/x873-install.XXXXXXXX)
    trap finish EXIT
    trap 'exit 1' HUP INT TERM
    for name in "${!paths[@]}"; do
        path=${paths[$name]}
        if [[ -f $path ]]; then cp -p -- "$path" "$backup/${name//\//_}"; fi
    done
    if [[ $operation == uninstall ]]; then
        systemctl stop "$unit"
        changed=1
        systemctl disable "$unit"
        for path in "${paths[@]}"; do rm -- "$path"; done
        systemctl daemon-reload
        echo "X873 removed."
        return
    fi
    changed=1
    write_files
    systemctl daemon-reload
    started=1
    systemctl start "$unit"
    for ((i=0; i<50; i++)); do
        if [[ -f /run/x873/ready ]] && systemctl is-active --quiet "$unit"; then
            systemctl enable "$unit"
            echo "X873 v0.2.3 is monitoring GPIO4 and enabled at boot."
            return
        fi
        sleep 0.1
    done
    die "Monitor not ready. Check journalctl -u x873.service"
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    deploy install
fi
