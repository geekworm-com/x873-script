# X873 V2.0 test checklist

## Board checks

All checks are pending on Bookworm with libgpiod 1.x. Use a disposable microSD image.
Record the OS version, board revision and jumper position. Follow the
[installation and button instructions](README.md). No instruments are needed.

- [ ] Confirm the service is enabled at boot and idle for 10 minutes without a restart.
- [ ] Start with a single press. Hold for 1 second and verify one reboot and a fast LED blink.
- [ ] Hold for 3 seconds. Check for slow blinking and power-off, then a single-press restart.
- [ ] Repeat with `sudo x873off`. Verify power-off at the board even if SSH disconnects.
- [ ] Disconnect power before changing the auto-on jumper. Test power restoration in both positions.
- [ ] Install, uninstall and reinstall from the same checkout. Check that unrelated files are unchanged.

Stop on unexpected power loss or filesystem warnings. After startup, check
`sudo journalctl -b -p warning` and save the [service logs](README.md#troubleshooting).
Exclude the 7-second forced power cut from routine tests.

## Optional diagnostics

- [ ] **BCM17 lifetime during shutdown.** The [reference script](https://github.com/suptronics/x873v2.0/blob/HEAD/x873-bookworm.sh) exports BOOT via sysfs,
  drives it high and never explicitly unexports it. The GPIO17 holder exits
  when systemd stops the service. Does the board keep the Pi powered until the
  filesystems are unmounted? If premature power loss or filesystem recovery
  occurs, compare BOOT release and supply loss with serial shutdown logs.
- [ ] **BCM23 request and BCM4 response.** The reference drives BUTTON high
  for two seconds, then low. An independent loop handles BCM4. The monitor can now
  submit poweroff before the separate pulse command finishes. Check whether
  the command completes the low transition on both libgpiod versions. What
  waveform and shutdown margin does the board actually provide? If shutdown stalls, reboots or cuts power too early, compare logs
  with a simultaneous capture of BCM23 and BCM4 when equipment is available.

## Deferred work

- [ ] Evaluate `gpiomon` for lower idle CPU use. Compare it with 100 ms
  polling on libgpiod 1.x and 2.x. Verify that a sustained high signal
  still triggers shutdown after 600 ms without waiting for a falling edge,
  and that `x873off` can check readiness without competing for GPIO4.

## Shared script provenance

Adapted from Geekworm revision 8018ed2. The service and command supply the GPIO
offsets. The monitor supervises BOOT and uses Linux uptime for pulse timing.
The software button uses a two-second timed pulse (by codex on 2026.12.22).
