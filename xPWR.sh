#!/bin/bash
# Monitor a board pulse and own BOOT for the service lifetime. by codex on 2026.12.22
set -eu
die() { echo "$*" >&2; exit 1; }
[[ $# == 3 && $1 =~ ^[0-9]+$ && $2 =~ ^[0-9]+$ && $3 =~ ^[0-9]+$ ]] ||
    die "Usage: $0 <gpio_chip> <shutdown_pin> <boot_pin>"
GPIOCHIP=$1
SHUTDOWN=$2
BOOT=$3
run=${RUNTIME_DIRECTORY:-}

# Use & so $! identifies the child we can supervise, stop and reap.
# libgpiod 1.x releases the line on exit. Avoid detaching with -b:
# gpioset -m signal -b "$GPIOCHIP" "$BOOT=1"
gpioset -m signal "$GPIOCHIP" "$BOOT=1" &
owner=$!
cleanup() {
    if [[ -n $run ]]; then rm -f "$run/ready"; fi
    kill "$owner" 2>/dev/null || true
    wait "$owner" 2>/dev/null || true
}
trap cleanup EXIT
trap 'exit 0' TERM INT

read_pin() {
    level=$(gpioget "$GPIOCHIP" "$SHUTDOWN") || die "Cannot read GPIO$SHUTDOWN"
    [[ $level == 0 || $level == 1 ]] || die "Invalid GPIO$SHUTDOWN value"
    kill -0 "$owner" 2>/dev/null || die "Lost BOOT GPIO$BOOT"
}

# Ignore a pulse already in progress at startup.
while true; do
    sleep 0.1
    read_pin
    [[ $level == 0 ]] && break
done
echo "Monitoring GPIO$SHUTDOWN"
if [[ -n $run ]]; then : > "$run/ready"; fi

# Linux uptime is in seconds with two decimals. Avoid wall-clock adjustments.
clock_ms() {
    read -r up _ < /proc/uptime
    now=$((10#${up/./} * 10))
}

while true; do
    read_pin
    # Poll every 100 ms while idle to limit gpioget calls and reduce the
    # detection delay of the old 200 ms loop. Sample every 20 ms while HIGH
    # to distinguish reboot and shutdown pulses. by codex on 2026.12.22
    if [[ $level == 0 ]]; then sleep 0.1; continue; fi
    clock_ms
    start=$now
    while [[ $level == 1 ]]; do
        sleep 0.02
        read_pin
        clock_ms
        elapsed=$((now - start))
        if (( elapsed > 600 )); then break; fi
    done
    # Log even ignored pulses. For shutdown this is time to the threshold,
    # since we act before waiting for the falling edge.
    echo "GPIO$SHUTDOWN: pulse duration = $elapsed ms"
    (( elapsed > 200 )) || continue

    if [[ -n $run ]]; then rm -f "$run/ready"; fi
    action=poweroff
    if (( elapsed <= 600 )); then
        if [[ -n $run && -f $run/request ]]; then
            read -r until_ms < "$run/request"
            (( now >= until_ms )) || die "Reboot blocked during shutdown"
        fi
        action=reboot
    fi
    echo "GPIO$SHUTDOWN: requesting $action"
    systemctl --no-block "$action"
    # Hold BOOT until systemd stops us, even if shutdown takes time.
    wait "$owner" || true
    die "BOOT holder stopped before shutdown"
done
