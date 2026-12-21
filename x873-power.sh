#!/bin/bash
# Adapt shared GPIO calls for X873 without changing the common scripts. by codex on 2026.12.21
set -eu
export LC_ALL=C
runtime=/run/x873
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)

detect_tools() {
    local tool version major
    # Reject mismatched GPIO tools before claiming lines. by codex on 2026.12.21
    api=2
    for tool in gpioset gpioget; do
        version=$(gpio_tool "$tool" --version) || return 1
        [[ $version =~ libgpiod\)\ v?([12])\. ]] || {
            echo "Unsupported $tool version: $version" >&2
            return 1
        }
        major=${BASH_REMATCH[1]}
        [[ $api == "$major" ]] || {
            echo "main targets Trixie with libgpiod 2.x. For Bookworm, use the bookworm branch." >&2
            return 1
        }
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

# Scope GPIO ownership and command checks to this controller.
gpio_tool() { command "$@"; }

read_signal() {
    local sample
    sample=$(gpio_tool gpioget --numeric -c 0 4) || return 1
    [[ $sample == 0 || $sample == 1 ]] || return 1
    printf '%s\n' "$sample"
}

request_off() {
    local last
    exec 9>"$runtime/lock"
    flock -n 9 || return 1
    [[ -f $runtime/ready && $(read_signal) == 0 ]] || {
        echo "X873 is busy or not armed" >&2
        return 1
    }
    clock_ms
    if [[ -f $runtime/request ]]; then
        read -r last < "$runtime/request"
        (( now - last >= 10000 )) || { echo "Request already pending" >&2; return 1; }
    fi
    echo "$now" > "$runtime/pending"
    mv "$runtime/pending" "$runtime/request"
    gpioset() {
        [[ $* == '-c 0 -t 2s,0 23=1' ]] || return 1
        gpio_tool gpioset "$@"
    }
    source "$here/xSoft.sh" 0 23
}

cleanup() {
    rm -f "$runtime/ready"
    if [[ -n ${owner:-} ]]; then
        kill "$owner" 2>/dev/null || true
        wait "$owner" 2>/dev/null || true
    fi
}

start_holder() { exec gpioset "$@"; }

hold_boot() {
    start_holder -c 0 17=1 &
    owner=$!
    sleep 0.1
    kill -0 "$owner"
}

monitor() {
    trap cleanup EXIT
    trap 'exit 0' TERM INT

    # Keep the BOOT holder in the service and wait for an idle input.
    gpioset() {
        [[ $* == '-z -c 0 17=1' ]] || return 1
        hold_boot
        local level
        while true; do
            kill -0 "$owner" || return 1
            level=$(read_signal)
            [[ $level == 0 ]] && break
            sleep 0.1
        done
        echo "X873 v0.2.2 monitoring GPIO4 with libgpiod $api.x"
        : > "$runtime/ready"
    }
    gpioget() {
        [[ $* == '--numeric -c 0 4' ]] || return 1
        kill -0 "$owner" || return 1
        read_signal || { echo "Invalid GPIO4 read" >&2; return 1; }
    }
    # The root service accepts only the two actions emitted by xPWR.sh.
    sudo() {
        local last
        [[ $* == reboot || $* == poweroff ]] || return 1
        kill -0 "$owner" || return 1
        if [[ $1 == reboot && -f $runtime/request ]]; then
            read -r last < "$runtime/request"
            clock_ms
            if (( now - last < 10000 )); then
                echo "Unexpected reboot pulse during shutdown, refusing reboot" >&2
                return 1
            fi
        fi
        rm -f "$runtime/ready"
        systemctl --no-block "$1"
        sleep 30
        echo "Still waiting for systemd to stop the service" >&2
        wait "$owner" || true
        return 1
    }
    source "$here/xPWR.sh"
    main 0 4 17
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
