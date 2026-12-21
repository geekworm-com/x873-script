# Geekworm X873 V2.0 power management

**v0.2.3 test build for Raspberry Pi 4 Model B.** Hardware verification is
pending. Use a disposable microSD image without valuable data. Confirm the
shield revision yourself before installing. Software cannot identify the shield.

## Install on Raspberry Pi OS Bookworm

The `bookworm` branch requires **libgpiod 1.x**. For Raspberry Pi OS Trixie,
use the [`main` branch](https://github.com/geekworm-com/x873-script/tree/main).
Check your OS with `cat /etc/os-release` if unsure.

Installation, upgrades, rollback and removal use Bash and standard Linux tools.
No PWM overlay or fan service is needed.

Check the pogo pins and make sure GPIO4, GPIO17 and GPIO23 are free. Disable
conflicting overlays such as 1-Wire on GPIO4. If migrating from a legacy
installation, back up your files, retire the old X873 process and disable its
startup entry first. Remove any obsolete x873off shell alias. Never use the
legacy installer as a shutdown command.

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

A private repository requires GitHub access. If you already have a copy,
run the installation command from its directory. The installer can install
missing gpiod and util-linux packages. It leaves rc.local, config.txt
and shell profiles untouched.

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

The command sends a button pulse. A successful command alone does not confirm
power removal. Check the board LED and the next startup. A normal OS shutdown
may leave the shield powered. See the [functional checklist](TODO.md#board-checks).

## Upgrade or uninstall

Keep your previous copy. Stop the service on a test system before upgrading.
The installer checks previously installed files for local changes before upgrading.
Keep `install.sh` and `uninstall.sh` together for shared checks and rollback.
Run these commands in your Git checkout.

```sh
git fetch origin
git switch bookworm
git pull --ff-only
sudo bash x873-power.sh check
sudo systemctl stop x873.service
sudo bash install.sh
```

To remove a managed installation from this directory:

```sh
sudo bash uninstall.sh
```

Uninstall stops and disables the service and removes the tracked files.
Packages, logs and directories remain. To go back to v0.1.0, uninstall
v0.2.3 first, then follow the instructions in the retained version.
If deployment or startup fails, the installer attempts to restore the previous
files and boot settings. It leaves the monitor stopped for inspection. Check
the journal and boot settings before restarting the service manually.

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

The launcher passes chip 0 and offsets 4 and 17 to the monitor, and chip 0
and offset 23 to the button script. Use the service and x873off to retain
the board checks, GPIO ownership and error handling. Copies are installed
under /usr/local/lib/x873. Other projects' scripts are left alone.
See the [shared script license](#shared-script-license).

The monitor polls every 200 ms when idle and every 20 ms during a pulse.
The thresholds apply to the detected GPIO4 signal, separate from the time
your finger holds the button. Up to 200 ms is ignored. Over 200 through
600 ms requests reboot on release. Over 600 ms requests shutdown. Polling
latency, scheduling and system clock changes can affect these measurements.
The launcher waits for an idle input before arming and rejects invalid reads.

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
