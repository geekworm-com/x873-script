#!/bin/bash
# Simulate a button press, then explicitly drive the line low. by codex on 2026.12.22
set -eu
if ! [[ $# == 2 && $1 =~ ^[0-9]+$ && $2 =~ ^[0-9]+$ ]]; then
    echo "Usage: $0 <gpio_chip> <button_pin>" >&2
    exit 1
fi
GPIOCHIP=$1
BUTTON=$2

echo "Requesting safe shutdown..."
# v1 requires separate timed requests for HIGH and LOW.
release_button() { gpioset -m time -u 20000 "$GPIOCHIP" "$BUTTON=0"; }
trap release_button EXIT
trap "exit 1" HUP INT TERM
gpioset -m time -s 2 "$GPIOCHIP" "$BUTTON=1"
