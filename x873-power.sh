#!/bin/bash
# Let the shared scripts handle timing. Keep board and service guards here. by codex on 2026.12.22
set -eu
cd -- "$(dirname -- "$0")"
run=/run/x873
die() { echo "$*" >&2; exit 1; }

grep -aq '^Raspberry Pi 4 Model B' /proc/device-tree/model &&
    gpiodetect | grep -q '^gpiochip0 .*bcm2711' || die "Expected Pi 4B and BCM2711 gpiochip0"
for tool in gpioset gpioget; do
    version=$("$tool" --version)
    [[ $version =~ libgpiod\)\ v?1\. ]] || die "bookworm requires libgpiod 1.x"
done
[[ ${1:-} != check ]] || exit 0

# Linux uptime has two fractional digits. Keep the 10-second guard independent of wall time.
recent_request() {
    read -r uptime _ < /proc/uptime
    now=${uptime/./}
    [[ -f $run/request ]] || return 1
    read -r last < "$run/request"
    (( 10#$now - 10#$last < 1000 ))
}

gpioget() {
    local value
    if [[ -n ${owner:-} ]]; then kill -0 "$owner" || die "GPIO17 holder lost"; fi
    value=$(command gpioget "$@") || die "Cannot read GPIO4"
    [[ $value == 0 || $value == 1 ]] || die "Invalid GPIO4 value"
    echo "$value"
}

if [[ ${1:-} == off ]]; then
    exec 9>"$run/lock"
    flock -n 9 && [[ -f $run/ready && $(gpioget 0 4) == 0 ]] || die "X873 is busy"
    if recent_request; then die "Shutdown already requested"; fi
    echo "$now" > "$run/pending"
    mv "$run/pending" "$run/request"
    # v1 releases on exit. Hold GPIO23 while xSoft sleeps, then explicitly drive it low.
    release_button() {
        wait "$button_pid"
        command gpioset -m time -u 20000 0 23=0
    }
    gpioset() {
        if [[ $2 == 23=1 ]]; then
            command gpioset -m time -s "$SLEEP" "$@" &
            button_pid=$!
            trap release_button EXIT
            trap 'exit 1' HUP INT TERM
        else
            trap - EXIT
            release_button
        fi
    }
    source ./xSoft.sh 0 23
    exit 0
fi
[[ ${1:-} == monitor ]] || die "Expected check, monitor or off"

# Keep BOOT asserted until systemd stops this process. Arm only after an idle sample.
gpioset() {
    [[ $* == "0 17=1" ]] || die "Unexpected BOOT pin"
    command gpioset -m signal "$@" &
    owner=$!
    trap 'rm -f "$run/ready"; kill "$owner" 2>/dev/null || true' EXIT
    trap 'exit 0' TERM INT
    sleep 0.1
    while true; do
        level=$(gpioget 0 4)
        [[ $level == 0 ]] && break
        sleep 0.1
    done
    echo "X873 monitoring GPIO4"
    : > "$run/ready"
}

# xPWR.sh calls sudo. This service already runs as root.
sudo() {
    [[ $* == poweroff || $* == reboot ]] || die "Unexpected power action"
    kill -0 "$owner"
    if [[ $1 == reboot ]] && recent_request; then die "Reboot blocked during shutdown"; fi
    rm -f "$run/ready"
    systemctl --no-block "$1"
    sleep 30
    echo "Waiting for systemd to stop X873" >&2
    wait "$owner" || true
    die "GPIO17 holder stopped before shutdown"
}

source ./xPWR.sh 0 4 17
