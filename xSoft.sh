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
gpioset -c "$GPIOCHIP" -t 2s,0 "$BUTTON=1"
