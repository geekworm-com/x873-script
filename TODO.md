# X873 V2.0 engineering follow-up

Open questions for future investigation. Neither requires measurements from
the user during routine functional testing. Baseline: [SupTronics Bookworm
script](https://github.com/suptronics/x873v2.0/blob/HEAD/x873-bookworm.sh).

- [ ] **BCM17 lifetime during shutdown.** The reference exports BOOT via sysfs,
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

## Shared script provenance

The root scripts match Geekworm's Trixie revision 01c6fcc.
The Bookworm scripts come from main revision 8018ed2. The only local edit
is changing SLEEP from 4 to 2 seconds in bookworm/xSoft.sh to match the
X873 button pulse (by codex on 2026.12.21). Keep GPIO offsets in the launcher.
