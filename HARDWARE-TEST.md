# X873 V2.0 functional checks — v0.2.3

All board tests pending. Test Bookworm with libgpiod 1.x. Use a disposable microSD image without valuable data.
Record the OS version, board revision, jumper setting and observed result.
Use the power LED, a terminal or SSH, and system logs. No instruments required.
Stop on unexpected power loss or filesystem errors.

- [ ] Follow the README to install and start the service. Check the monitoring
      message and observe 10 minutes without an unexpected reboot or shutdown.
- [ ] Confirm the service is enabled at boot. With the board off and supply connected,
      press once to start. Check the service is active after boot.
- [ ] Hold for 1 second and release. Look for fast blinking and exactly one
      reboot. Confirm the Pi comes back online and the service starts.
- [ ] Hold for 3 seconds and release. Look for slow blinking and power-off.
      Press once to start again. Check for filesystem recovery warnings.
- [ ] Save work and run `sudo /usr/local/bin/x873off`. Check that the board
      powers off and starts again on one press. A lost SSH connection alone
      does not prove power-off.
- [ ] With supply disconnected, change the auto-on jumper. Check startup on
      supply restoration in both positions.
- [ ] Check upgrades from v0.1.0, v0.2.0, v0.2.1 and v0.2.2, rollback and uninstall on the test image. Confirm unrelated
      rc.local entries and shell profiles are unchanged.

Use `sudo journalctl -u x873.service -b -1` for the previous boot if retained.
Check `sudo journalctl -b -p warning` after startup. Save logs for any anomaly.
A 7-second hold forcibly cuts power and is excluded from routine testing.
See [engineering follow-up](TODO.md) for optional electrical diagnostics.
