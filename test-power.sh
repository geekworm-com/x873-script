#!/bin/bash
# Run both pairs of shared scripts against fake tools only. by codex on 2026.12.21
set -eu
cd -- "$(dirname -- "$0")"
source ./x873-power.sh
runtime=$(mktemp -d)
trap 'rm -f "$runtime"/{log,ready,request,pending,lock,actions,levels,time,boot}; rmdir "$runtime"' EXIT
flock() { return 0; }
clock_ms() { now=100; }
systemctl() { echo "$*" >> "$runtime/actions"; }
start_holder() { echo "$*" > "$runtime/boot"; }
kill() { return 0; }
wait() { builtin wait "$@"; }
sleep() {
    if [[ $1 == 0.1 && -n ${owner:-} ]]; then
        builtin wait "$owner" 2>/dev/null || true
    fi
    if [[ $1 == 30 ]]; then exit 0; fi
}
date() { local t; read -r t <&7 || return 1; printf '%013d000000\n' "$((1700000000000 + t))"; }
gpio_tool() {
    local value
    if [[ $2 == --version ]]; then
        echo "$1 (libgpiod) v$fake_version.1.0"
        return
    fi
    echo "$*" >> "$runtime/log"
    if [[ $1 == gpioget ]]; then
        read -r value <&8 || return 1
        echo "$value"
    fi
}

# Keep errexit active inside the shared scripts, including expected failures.
run_case() {
    local expected=$1 status
    : > "$runtime/actions"
    : > "$runtime/log"
    printf '%s\n' "$2" > "$runtime/levels"
    printf '%s\n' "$3" > "$runtime/time"
    set +e
    ( set -e; monitor ) 8< "$runtime/levels" 7< "$runtime/time"
    status=$?
    set -e
    if [[ $expected == fail ]]; then
        [[ $status != 0 && ! -s $runtime/actions ]]
    else
        [[ $status == 0 && $(cat "$runtime/actions") == "--no-block $expected" ]]
    fi
    [[ ! -e $runtime/ready ]]
}

for fake_version in 1 2; do
    detect_tools
    [[ $api == "$fake_version" ]]
    rm -f "$runtime/request"
    run_case reboot $'1\n0\n1\n0' $'1000\n1300\n1300'
    if [[ $api == 1 ]]; then
        [[ $(cat "$runtime/boot") == '-m signal 0 17=1' ]]
        grep -qx 'gpioget 0 4' "$runtime/log"
    else
        [[ $(cat "$runtime/boot") == '-c 0 17=1' ]]
        grep -qx 'gpioget --numeric -c 0 4' "$runtime/log"
    fi
    run_case reboot $'0\n1\n0' $'1000\n1600\n1600'
    run_case fail $'0\n1\n0\nbad' $'1000\n1200\n1200'
    run_case fail $'0\n1\nbad' $'1000\n1300\n1300'
    run_case fail $'0\n1' $'1000\n1300\n1300'
    : > "$runtime/log"
    : > "$runtime/ready"
    echo 0 > "$runtime/levels"
    ( request_off ) 8< "$runtime/levels"
    if [[ $api == 1 ]]; then
        [[ $(cat "$runtime/boot") == '-m time -s 2 0 23=1' ]]
        [[ $(cat "$runtime/log") == $'gpioget 0 4\ngpioset -m time -u 20000 0 23=0' ]]
    else
        [[ $(cat "$runtime/log") == $'gpioget --numeric -c 0 4\ngpioset -c 0 -t 2s,0 23=1' ]]
    fi
    if ( request_off ) 8< "$runtime/levels"; then exit 1; fi
    run_case fail $'0\n1\n0' $'1000\n1300\n1300'
    run_case poweroff $'0\n1' $'1000\n1601'
    echo "PASS shared power scripts, libgpiod $api.x"
done
fake_version=3
if detect_tools; then exit 1; fi
echo "PASS unsupported tool rejection"
