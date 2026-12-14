# Geekworm x873-script v0.1.0

Local engineering preview for **X873 V2.0 + Raspberry Pi 4 Model B**.
Target: Raspberry Pi OS Bookworm, systemd, distribution Python 3 and
python3-libgpiod 1.x. No board validation yet. Use a disposable test system.
Do not install on a workstation, a production NAS, another board revision or Pi 5.
The software cannot detect the attached shield.

## How it works

| Physical action | Expected board behavior |
| --- | --- |
| Single press when off | Power on |
| Hold 1 second and release | Reboot with service running |
| Hold 3 seconds and release | Orderly shutdown with service running |
| Hold 7 seconds | Hardware power cut, possible data loss |
| Auto-on jumper fitted | Start when supply returns |

The controller encodes the button action. Linux measures **BCM4 high time**,
not finger contact time. Up to 200 ms is ignored. Over 200 through 600 ms
requests reboot on release. Over 600 ms requests poweroff even while high.
The daemon uses kernel edge timestamps and a 10 ms idle wait. An already-high
input at startup must fall before arming. No user-space timing is hard real time.

| BCM | Header | Role |
| --- | --- | --- |
| 4 | 7 | Active-high board signal, both edges |
| 17 | 11 | BOOT, requested high for the service lifetime |
| 23 | 16 | Software button, normally low, driven high for approximately 2 s |

The old sysfs values 516/529/535 correspond to base 512 on the reference
system. This build checks gpiochip0 for a bcm2711 label and uses line offsets.
One owner holds both outputs. A root-only Unix socket accepts an explicit OFF
request. The daemon keeps monitoring during the pulse and defers any resulting
OS action until BCM23 returns low. Repeat requests are blocked for 10 s.
Without feedback on BCM4 there is no automatic OS action. A successful
systemctl submission is latched until service stop. On ordinary exit the daemon
attempts to restore BCM23 low before releasing the lines. It never deliberately
drives BOOT low. Levels after release or a crash are unspecified. Service stop
can precede filesystem unmount. Complete the functional checks before
using valuable storage. See [functional checks](HARDWARE-TEST.md) and [open questions](TODO.md).

## Prepare the test Pi

Back up the image and use SSH or a local console. Confirm pogo contact and board
revision. Check BCM4 for 1-Wire and all three lines for other consumers.
Never run two power managers. From this directory on the test Pi:

```sh
sudo apt update
sudo apt install python3-libgpiod gpiod
gpiodetect
gpioinfo gpiochip0
type -a x873off || true
grep -nEi 'x873|shutdown|button' /etc/rc.local ~/.bashrc
/usr/bin/python3 -B -m unittest -v
```

Missing legacy files are fine. If migrating, back up the originals. Disable
only the old X873 launch entry and retire its running process under supervision.
Review any lines previously commented out by the old installer individually.
Remove the obsolete x873off alias from your shell startup file and use
`unalias x873off` if defined. The legacy x873-bookworm.sh is an installer.
Never use it as a shutdown command. This project edits neither rc.local nor
shell profiles. Installation refuses active-looking X873 lines in rc.local.

## Install and start

Run from a trusted local copy. Installation writes files and reloads systemd.
Starting the service enables real GPIO and OS power actions.

```sh
sudo /usr/bin/python3 -B manage.py install
sudo systemd-analyze verify /etc/systemd/system/x873.service
sudo systemctl start x873.service
sudo systemctl status x873.service
sudo journalctl -u x873.service -b -n 50 --no-pager
```

Check for the monitoring message and watch for unexpected actions while idle.
Only after successful checks, use `sudo systemctl enable x873.service` for boot.
For a deliberate full shutdown test, save all work and run
`sudo /usr/local/bin/x873off`. Acceptance confirms the request only.
Ordinary OS halt may leave the shield powered.

## Upgrade, rollback and removal

Keep a known-good copy. Record whether the service was enabled and active.
Save work before stopping the service on the test Pi.
For an upgrade run from the new directory:

```sh
sudo systemctl stop x873.service
sudo /usr/bin/python3 -B manage.py upgrade
sudo systemctl start x873.service
sudo journalctl -u x873.service -b -n 50 --no-pager
```

To roll back, repeat with the retained compatible version. For removal:

```sh
sudo systemctl stop x873.service
sudo /usr/bin/python3 -B manage.py uninstall
```

Removal disables the unit and removes tracked files only. Dependencies,
directories and journal history remain. The manifest in /usr/local/lib/x873
protects edited files from replacement. Resolve conflicts manually after backup.
On a caught deployment error the tool attempts to restore file contents.
Recheck enablement after a failed uninstall. No operation reboots the Pi.

## Troubleshooting

Use `sudo journalctl -fu x873.service` on a second console. Look for measured
widths, GPIO23 transitions and the requested action. Check the previous boot
with `sudo journalctl -u x873.service -b -1` if persistent logs exist.
For busy lines, missing bindings, unexpected chip labels or repeated failures,
stop testing and inspect the hardware and OS. After correcting the cause,
use `sudo systemctl reset-failed x873.service` before starting again.
If feedback is missing or an action stalls, check the journal before retrying.

## References

- [X873 V2.0 hardware and pin diagrams](https://suptronics.com/Raspberrypi/Storage/x873-v2.0_hardware.html)
- [Original Bookworm implementation](https://github.com/suptronics/x873v2.0/blob/HEAD/x873-bookworm.sh)
- [Legacy setup instructions](https://suptronics.com/Raspberrypi/Storage/x873-v2.0_software.html)
- [Geekworm X735 service reference](https://github.com/geekworm-com/x735-script)
- [Bookworm GPIO ownership caveat](https://manpages.debian.org/bookworm/gpiod/gpioset.1.en.html)
