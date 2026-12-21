# Geekworm X873 V2.0 power management

**v0.2.1 test build for Raspberry Pi 4 Model B.** Hardware verification is
pending. Use a disposable microSD image without valuable data. Confirm the
shield revision yourself before installing. Software cannot identify the shield.

## Install

Use the same branch for Raspberry Pi OS Bookworm and Trixie. The installer
detects the installed libgpiod command-line tools. No PWM overlay, fan service
or Python GPIO binding is needed. Python 3 is used for deployment and rollback.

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
git clone https://github.com/geekworm-com/x873-script.git
cd x873-script
sudo bash install.sh
sudo systemctl status x873.service --no-pager
```

A private repository requires GitHub access. If you already have a copy,
run the installation command from its directory. The installer can install
missing gpiod, python3 and util-linux packages. It leaves rc.local, config.txt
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
may leave the shield powered. See the [functional checklist](HARDWARE-TEST.md).

## Upgrade or uninstall

Keep your previous copy. Stop the service on a test system before upgrading.
The installer recognizes v0.1.0 and v0.2.0 manifests and checks managed file contents
before upgrading. For a Git checkout:

```sh
git pull --ff-only
sudo systemctl stop x873.service
sudo bash install.sh
```

To remove a managed installation from this directory:

```sh
sudo bash uninstall.sh
```

Uninstall stops and disables the service and removes the tracked files.
Packages, logs and directories remain. To go back to v0.1.0, uninstall
v0.2.1 first, then follow the instructions in the retained version.
File deployment errors trigger an attempt to restore the previous files.
A service startup failure requires checking the logs and retrying or rolling
back manually. Check boot enablement after any failure.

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
consumer with `gpioinfo gpiochip0` on v1 or `gpioinfo -c 0` on v2.

## How it works

| BCM | Header pin | Function |
| --- | --- | --- |
| 4 | 7 | Active-high signal from the board |
| 17 | 11 | BOOT held high by a supervised gpioset process |
| 23 | 16 | Software button driven high for about two seconds, then low |

The X873 launcher selects the shared scripts by the installed GPIO tools.

| Tools | Monitor | Software button |
| --- | --- | --- |
| 1.x (Bookworm) | [bookworm/xPWR.sh](bookworm/xPWR.sh) | [bookworm/xSoft.sh](bookworm/xSoft.sh) |
| 2.x (Trixie) | [xPWR.sh](xPWR.sh) | [xSoft.sh](xSoft.sh) |

The launcher passes chip 0 and offsets 4 and 17 to the monitor, and chip 0
and offset 23 to the button script. Use the service and x873off to retain
the board checks, GPIO ownership and error handling. Copies are installed
under /usr/local/lib/x873. Other projects' scripts are left alone.
See [shared script licensing](LICENSE.shared).

The monitor polls every 200 ms when idle and every 20 ms during a pulse.
The thresholds apply to the detected GPIO4 signal, separate from the time
your finger holds the button. Up to 200 ms is ignored. Over 200 through
600 ms requests reboot on release. Over 600 ms requests shutdown. Polling
latency, scheduling and system clock changes can affect these measurements.
The launcher waits for an idle input before arming and rejects invalid reads.

The independent software button command uses timed requests on libgpiod 1.x
and a timed toggle on 2.x. The monitor can request poweroff during the pulse.
For 10 seconds after a software request, duplicate requests are rejected.
An unexpected reboot pulse during that interval stops the monitor with an
error so systemd can restart it. Check the journal if the board stays on.
Line levels after release are unspecified. See [open questions](TODO.md).

## Simulation

Run these from the source directory without sudo. The tests use fake GPIO and
system commands and temporary deployment directories.

```sh
bash test-power.sh
python3 -B -m unittest -v
```

## References

- [X873 V2.0 hardware and pin diagrams](https://suptronics.com/Raspberrypi/Storage/x873-v2.0_hardware.html)
- [Original Bookworm implementation](https://github.com/suptronics/x873v2.0/blob/HEAD/x873-bookworm.sh)
- [Legacy setup instructions](https://suptronics.com/Raspberrypi/Storage/x873-v2.0_software.html)
- [Bookworm gpioset](https://manpages.debian.org/bookworm/gpiod/gpioset.1.en.html)
- [Trixie gpioset](https://manpages.debian.org/trixie/gpiod/gpioset.1.en.html)
