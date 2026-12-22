# Geekworm X873 V2.0 power management

English · [简体中文](README.zh-CN.md)

**v0.2.4 test build for Raspberry Pi 4 Model B.** Hardware verification is
pending. Use a disposable microSD image without valuable data. Confirm the
shield revision yourself before installing. Software cannot identify the shield.

## Install on Raspberry Pi OS Bookworm

The `bookworm` branch requires **libgpiod 1.x**. For Raspberry Pi OS Trixie,
use the [`main` branch](https://github.com/geekworm-com/x873-script/tree/main).
Check your OS with `cat /etc/os-release` if unsure.

Use a clean test image. Check the pogo pins and make sure GPIO4, GPIO17 and
GPIO23 are free. Disable conflicting overlays such as 1-Wire on GPIO4.
No PWM overlay or fan service is needed.

On the test Pi, save your work before starting. Installation starts the
power monitor and enables it at boot after the first valid idle sample.

```sh
sudo apt update
sudo apt install -y git
git clone -b bookworm https://github.com/geekworm-com/x873-script.git
cd x873-script
sudo bash install.sh
sudo systemctl status x873.service --no-pager
```

If you already have a copy,
run the installation command from its directory. The installer can install
missing gpiod and util-linux packages. It leaves rc.local, config.txt
and shell profiles untouched.

## Manjaro ARM (untested)

**Manjaro ARM has not been tested on hardware.** Use a Raspberry Pi 4B with
systemd and BCM2711 on gpiochip0. Skip the APT commands above. If GPIO tools
or `flock` are missing, the installer prints the command below and exits.
Review the full system upgrade before running it yourself.

```sh
sudo pacman -Syu --needed libgpiod util-linux
gpioset --version
```

Use [main](https://github.com/geekworm-com/x873-script/tree/main) for libgpiod 2.x
or [bookworm](https://github.com/geekworm-com/x873-script/tree/bookworm) for 1.x.
From the matching branch directory, run `sudo bash install.sh` and check
`sudo systemctl status x873.service --no-pager`.

## Use the power button

| Action | Expected behavior |
| --- | --- |
| Press once while off | Start the Pi |
| Hold for 1 second and release | Reboot |
| Hold for 3 seconds and release | Request an orderly shutdown |
| Hold for 7 seconds | Force a power cut, risking data loss |
| Fit the auto-on jumper with supply disconnected | Start when power returns |

For a software shutdown, save your work and run:

```sh
sudo x873off
```

The installer puts `x873off` in `/usr/local/bin`. With the service running, you can use the command from any directory without an alias. If sudo cannot find it, use `sudo /usr/local/bin/x873off`.

The command sends a button pulse. A successful command alone does not confirm
power removal. Check the board LED and the next startup. A normal OS shutdown
may leave the shield powered. See the [functional checklist](TODO.md#board-checks).

## Uninstall or update

**Back up any edits to installed files first.** Uninstall stops the service
and removes the installed copies of `xPWR.sh`, `xSoft.sh`, `x873off` and
`x873.service`, including local edits. It rejects symbolic links at those
paths and leaves other files, custom systemd drop-ins and debug logs in place.

To uninstall, run this command from the project directory, even after a pull.

```sh
sudo bash uninstall.sh
```

To update the current branch, run these commands in order. Stop if a step fails.

```sh
git pull --ff-only
sudo bash uninstall.sh
sudo bash install.sh
sudo systemctl status x873.service --no-pager
```

To switch branches, uninstall first, then run `git switch main` or
`git switch bookworm`. Update the selected branch with `git pull --ff-only`,
reinstall and check the service.

## Troubleshooting

```sh
gpiodetect
gpioset --version
sudo journalctl -u x873.service -b -n 60 --no-pager
sudo systemctl is-enabled x873.service
```

Check for the monitoring message, GPIO errors and the requested action.
For previous boot logs, use `sudo journalctl -u x873.service -b -1` if retained.
If the controller reports busy, missing feedback or unexpected power loss,
inspect the logs and contacts before retrying. Check for a competing GPIO
consumer with `gpioinfo gpiochip0`.

## How it works

| BCM | Header pin | Function |
| --- | --- | --- |
| 4 | 7 | Active-high signal from the board |
| 17 | 11 | BOOT held high by a supervised gpioset process |
| 23 | 16 | Software button driven high for about two seconds, then low |

This branch includes [xPWR.sh](xPWR.sh) for monitoring and
[xSoft.sh](xSoft.sh) for software shutdown on Bookworm.

The installer checks the Pi model, GPIO chip and libgpiod version.
`x873.service` runs `xPWR.sh 0 4 17` directly. The `x873off` command runs
`xSoft.sh 0 23`. Both scripts are installed under `/usr/local/lib/x873`.
See the [shared script license](#shared-script-license).

The monitor waits 100 ms between idle checks and 20 ms during a pulse.
The thresholds apply to the detected GPIO4 signal, separate from the time
your finger holds the button. Up to 200 ms is ignored. Over 200 through
600 ms requests reboot on release. Over 600 ms requests shutdown. Polling
latency, scheduling and the 10 ms resolution of Linux uptime affect timing.
The monitor waits for an idle input before arming and rejects invalid reads.

The software button uses timed GPIO requests. The monitor can request poweroff during the pulse.
For 10 seconds after a software request, duplicate requests are rejected.
An unexpected reboot pulse during that interval stops the monitor with an
error so systemd can restart it. Check the journal if the board stays on.
Line levels after release are unspecified. See [optional diagnostics](TODO.md#optional-diagnostics).

## References

- [X873 V2.0 hardware and pin diagrams](https://suptronics.com/Raspberrypi/Storage/x873-v2.0_hardware.html)
- [Original Bookworm implementation](https://github.com/suptronics/x873v2.0/blob/HEAD/x873-bookworm.sh)
- [Legacy setup instructions](https://suptronics.com/Raspberrypi/Storage/x873-v2.0_software.html)
- [Bookworm gpioset](https://manpages.debian.org/bookworm/gpiod/gpioset.1.en.html)

## Shared script license

The following notice applies to `xPWR.sh` and `xSoft.sh`.

```text
MIT License

Copyright (c) 2023 Geekworm.com

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```
