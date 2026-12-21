#!/bin/bash
# Separate the X873 monitor from its two-second button pulse. by codex on 2026.12.21
set -eu
export LC_ALL=C
runtime=/run/x873

detect_tools() {
    local tool version major
    api=
    for tool in gpioset gpioget; do
        version=$("$tool" --version) || return 1
        [[ $version =~ libgpiod\)\ v?([12])\. ]] || {
            echo "Unsupported $tool version: $version" >&2
            return 1
        }
        major=${BASH_REMATCH[1]}
        [[ -z $api || $api == "$major" ]] || {
            echo "Mismatched GPIO tools" >&2
            return 1
        }
        api=$major
    done
}

check_board() {
    grep -aq '^Raspberry Pi 4 Model B' /proc/device-tree/model &&
        gpiodetect | grep -E '^gpiochip0 .*bcm2711' >/dev/null || {
        echo "Expected Raspberry Pi 4 Model B and BCM2711 gpiochip0" >&2
        return 1
    }
    detect_tools
}

clock_ms() {
    local seconds fraction rest
    IFS=' .' read -r seconds fraction rest </proc/uptime
    fraction=${fraction}000
    now=$((10#$seconds * 1000 + 10#${fraction:0:3}))
}

read_signal() {
    local sample
    if [[ $api == 1 ]]; then
        sample=$(gpioget 0 4) || return 1
    else
        sample=$(gpioget --numeric -c 0 4) || return 1
    fi
    [[ $sample == 0 || $sample == 1 ]] || return 1
    level=$sample
}

hold_boot() {
    if [[ $api == 1 ]]; then
        gpioset -m signal 0 17=1 &
    else
        gpioset -c 0 17=1 &
    fi
    owner=$!
}

# v1 releases between requests. Always attempt an explicit low after a high pulse.
pulse() {
    local result=0
    if [[ $api == 1 ]]; then
        trap 'gpioset -m time -u 20000 0 23=0 || true; exit 1' HUP INT TERM
        gpioset -m time -s 2 0 23=1 || result=$?
        gpioset -m time -u 20000 0 23=0 || return 1
        trap - HUP INT TERM
        return "$result"
    fi
    gpioset -c 0 -t 2s,0 23=1
}

reset_monitor() {
    armed=0
    start=-1
    action=
    soft_until=0
}

sample_signal() {
    local width
    if (( !armed )); then
        if (( !level )); then armed=1; fi
        return 0
    fi
    if (( start < 0 )); then
        if (( level )); then start=$now; fi
        return 0
    fi
    width=$((now - start))
    if (( width > 600 )); then
        action=poweroff
    elif (( level )); then
        return 0
    elif (( width > 200 && !soft_until )); then
        action=reboot
    fi
    echo "GPIO4 high for $width ms, result=${action:-ignored}"
    start=-1
}

cleanup() {
    rm -f "$runtime/ready"
    if [[ -n ${owner:-} ]]; then
        kill "$owner" 2>/dev/null || true
        wait "$owner" 2>/dev/null || true
    fi
}

monitor() {
    local stamp
    reset_monitor
    trap cleanup EXIT
    trap 'exit 0' TERM INT
    read_signal || { echo "Cannot read GPIO4" >&2; return 1; }
    hold_boot
    sleep 0.1
    while true; do
        kill -0 "$owner" 2>/dev/null || { echo "Lost GPIO17 owner" >&2; return 1; }
        read_signal || { echo "Invalid GPIO4 read" >&2; return 1; }
        clock_ms
        if [[ -f $runtime/request ]]; then
            read -r stamp < "$runtime/request"
            rm -f "$runtime/ready" "$runtime/request"
            soft_until=$((stamp + 10000))
            echo "Software shutdown requested"
        fi
        if (( soft_until && now >= soft_until && start < 0 )); then
            echo "No shutdown feedback within 10 seconds" >&2
            soft_until=0
        fi
        sample_signal
        if [[ -n $action ]]; then
            rm -f "$runtime/ready"
            echo "Requesting $action"
            systemctl --no-block "$action" || return 1
            sleep 30
            echo "Still waiting for systemd to stop the service" >&2
            wait "$owner" || true
            return 1
        fi
        if (( armed && !level && !soft_until )) && [[ ! -e $runtime/ready ]]; then
            echo "X873 v0.2.0 monitoring GPIO4 with libgpiod $api.x"
            : > "$runtime/ready"
        elif (( level || soft_until )) && [[ -e $runtime/ready ]]; then
            rm -f "$runtime/ready"
        fi
        sleep 0.02
    done
}

request_off() {
    exec 9>"$runtime/lock"
    flock -n 9 || return 1
    if [[ ! -f $runtime/ready || -e $runtime/request ]]; then
        echo "X873 is busy or not armed" >&2
        return 1
    fi
    clock_ms
    echo "$now" > "$runtime/pending"
    mv "$runtime/pending" "$runtime/request"
    echo "Sending the X873 shutdown pulse"
    pulse
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    check_board
    case ${1:-} in
        monitor) monitor ;;
        off) request_off ;;
        check) echo "Detected libgpiod $api.x" ;;
        *) exit 2 ;;
    esac
fi
