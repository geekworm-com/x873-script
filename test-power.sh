#!/bin/bash
# Simulate GPIO, time and power requests only. by codex on 2026.12.21
set -eu
cd -- "$(dirname -- "$0")"
source ./x873-power.sh
runtime=$(mktemp -d)
trap 'rm -f "$runtime"/{log,ready,request,pending,lock,actions}; rmdir "$runtime"' EXIT
systemctl() { echo "$*" >> "$runtime/actions"; }
gpioset() {
    if [[ $1 == --version ]]; then echo "gpioset (libgpiod) v$major_set.1.0"; return; fi
    echo "$*" >> "$runtime/log"
}
gpioget() {
    if [[ $1 == --version ]]; then echo "gpioget (libgpiod) v$major_get.1.0"; return; fi
    echo "$*" >> "$runtime/log"
    echo "$fake_level"
    return "$fake_result"
}
flock() { return 0; }
clock_ms() { now=100; }

for major_set in 1 2; do
    major_get=$major_set
    detect_tools
    [[ $api == "$major_set" ]]
    fake_level=0 fake_result=0
    : > "$runtime/log"
    read_signal
    hold_boot
    wait "$owner"
    pulse
    if [[ $api == 1 ]]; then
        expected=$'0 4\n-m signal 0 17=1\n-m time -s 2 0 23=1\n-m time -u 20000 0 23=0'
    else
        expected=$'--numeric -c 0 4\n-c 0 17=1\n-c 0 -t 2s,0 23=1'
    fi
    [[ $(cat "$runtime/log") == "$expected" ]]
    fake_level=bad
    if read_signal; then exit 1; fi
    fake_level=1 fake_result=1
    if read_signal; then exit 1; fi
done
major_get=1
if detect_tools; then exit 1; fi
major_set=3
if detect_tools; then exit 1; fi
echo "PASS GPIO commands and read failures"

sample() { now=$1 level=$2; sample_signal; }
for width in 100 200 201 600 601; do
    reset_monitor
    sample 0 0
    sample 1 1
    sample "$((1+width))" 0
    case $width in
        100|200) [[ -z $action ]] ;;
        201|600) [[ $action == reboot ]] ;;
        601) [[ $action == poweroff ]] ;;
    esac
done
reset_monitor
sample 0 1
sample 900 1
[[ -z $action && $armed == 0 ]]
sample 950 0
soft_until=11000
sample 1000 1
sample 1300 0
[[ -z $action ]]
sample 1400 1
sample 2000 1
[[ -z $action ]]
sample 2001 1
[[ $action == poweroff ]]
echo "PASS startup, thresholds and concurrent software shutdown"

api=2
if request_off; then exit 1; fi
: > "$runtime/ready"
request_off
[[ $(cat "$runtime/request") == 100 ]]
if request_off; then exit 1; fi
[[ ! -e $runtime/actions ]]
echo "PASS unarmed and duplicate request guards"

# Run the entire loop in a subshell with no process or system control.
hold_boot() { owner=mock; }
kill() { [[ $owner == mock ]]; }
wait() { return 0; }
sleep() { if [[ $1 == 30 ]]; then exit 0; fi; }
clock_ms() { now=$((index * 100)); }
read_signal() {
    index=$((index + 1))
    (( index <= 16 )) || return 1
    level=0
    if (( index >= 3 && index <= last_high )); then level=1; fi
    if (( index == fail_at )); then return 1; fi
}
index=0 fail_at=0 last_high=5
rm -f "$runtime/request"
( monitor )
[[ $(cat "$runtime/actions") == '--no-block reboot' ]]
: > "$runtime/actions"
last_high=14
echo 100 > "$runtime/request"
( monitor )
[[ $(cat "$runtime/actions") == '--no-block poweroff' ]]
: > "$runtime/actions"
fail_at=7
if ( monitor ); then exit 1; fi
[[ ! -s $runtime/actions && ! -e $runtime/ready ]]
echo "PASS one dispatch per action and fail-closed read handling"
