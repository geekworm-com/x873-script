#!/bin/bash  

#  Use gpiod instead of obsolete interface, and suuports ubuntu 23.04 also

# Make sure enough parameters are passed in  
if [ "$#" -ne 3 ]; then  
  echo "Usage: $0 <pwm_chip> <shutdown_pin> <boot_pin>"  
  exit 1  
fi  

GPIOCHIP=$1    
SHUTDOWN=$2  
BOOT=$3

# Checks if the passed parameter is an integer
re='^[0-9\.]+$'
if ! [[ $GPIOCHIP =~ $re ]] ; then
   echo "error: pwm_chip is not a number" >&2; exit 1
fi

if ! [[ $SHUTDOWN =~ $re ]] ; then
   echo "error: shutdown_pin is not a number" >&2; exit 1
fi

if ! [[ $BOOT =~ $re ]] ; then
   echo "error: button_pin is not a number" >&2; exit 1
fi

REBOOTPULSEMINIMUM=200  
REBOOTPULSEMAXIMUM=600  
  
# libgpiod 1.x releases BOOT when gpioset exits. Keep it high while monitoring.
# Alternative: daemonize with -b (by codex on 2026.12.22).
# gpioset -m signal -b "$GPIOCHIP" "$BOOT=1"
# Use & instead so $! identifies the child we can check, stop and reap.
gpioset -m signal "$GPIOCHIP" "$BOOT=1" &
owner=$!
release_boot() {
    kill "$owner" 2>/dev/null || true
    wait "$owner" 2>/dev/null || true
}
trap release_boot EXIT
trap 'exit 0' TERM INT
sleep 0.1
kill -0 "$owner" || exit 1
if declare -F on_boot_ready >/dev/null; then on_boot_ready; fi

while [ 1 ]; do  
  shutdownSignal=$(gpioget $GPIOCHIP $SHUTDOWN)  
  if [ $shutdownSignal -eq 0 ]; then  
    sleep 0.2  
  else  
    pulseStart=$(date +%s%N | cut -b1-13)  
    while [ $shutdownSignal -eq 1 ]; do  
      sleep 0.02  
      if [ $(($(date +%s%N | cut -b1-13)-$pulseStart)) -gt $REBOOTPULSEMAXIMUM ]; then  
        echo "Your device is shutting down on pin $SHUTDOWN, halting Rpi ..."  
        sudo poweroff  
        exit  
      fi  
      shutdownSignal=$(gpioget $GPIOCHIP $SHUTDOWN)  
    done  
    if [ $(($(date +%s%N | cut -b1-13)-$pulseStart)) -gt $REBOOTPULSEMINIMUM ]; then  
      echo "Your device is rebooting on pin $SHUTDOWN, recycling Rpi ..."  
      sudo reboot  
      exit  
    fi  
  fi  
done
