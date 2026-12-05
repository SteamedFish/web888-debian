# Known Issues — web888-debian

Open defects and limitations of the Debian port, with current evidence and
next steps. For planned work (not defects), see [`TODO.md`](TODO.md).
Hardware-verified facts live in
[`docs/research/hardware-facts.md`](../research/hardware-facts.md).

Resolved items are removed from this file once verified — see
[`CHANGELOG.md`](CHANGELOG.md) for their history. Section numbers are
stable: historical references to them (e.g. in the changelog) may point
at removed entries.

---

## 3. Admin-console DUC / reverse proxy — implemented; minor intentional divergences

RESOLVED 2026-08-30 (websdr 2026.730-11): the stock `noip2`/`frpc` admin
Network-tab pages are wired to the packaged `noip-duc` / `frpc` services
via the new `web888-duc` / `web888-frpc` root helpers (patch 0024;
sudoers + two-phase systemd-run sandbox escape mirror the 0023
wificonfig pattern; services stay disabled until the first successful
configure). Divergences from stock, all intentional:

- The DUC validates with a real No-IP `nic/update` probe (helper exit
  code = the form's status map). The stock "No hosts defined on your
  account" status (101) is unreachable — the protocol cannot enumerate
  an account's hosts, so a bogus host surfaces as 103 instead. Stock's
  300 ("DUC start failed") is a websdr-internal pclose code that a
  child process cannot produce (exit codes wrap at 255); helper-side
  failures surface as "DUC internal error: 1" with the reason in the
  websdr log.
- The DUC updates exactly the host in the form's Host field, which the
  form now sends (`-H`) — stock never passed it to noip2, and noip-duc
  requires an explicit hostname.
- Public-IP discovery is server-side (No-IP dns/http) instead of the
  stock `-I eth0` interface address — correct behind NAT, where stock
  reported an RFC1918 address.
- The reverse-proxy register reply still carries upstream's stale
  `status` variable (the UI shows "Existing account, registration
  successful" regardless of the tunnel's actual state) and
  `rev_status_query` still always answers 201 ("pending") — stock UI
  semantics, deliberately untouched; judge the tunnel via
  `systemctl status frpc` / `journalctl -u frpc`.
- Passwords containing a single quote break the form's `sq()` shell
  quoting upstream of the helper (stock limitation, unchanged).

## 4. Minor / watchlist

- **Admin-UI WiFi AP mode depends on the dongle** — the Network-tab
  AP switch and Console-tab hotspot button (added 2026-08-20, see
  CHANGELOG) probe `iw list` at runtime and refuse on incapable
  hardware. The commonly shipped RTL8188EUS (`rtl8xxxu`) is
  client-only (managed+monitor); AP needs ath9k_htc / mt7601u /
  carl9170-class dongles (firmware shipped). For a new buy, an
  RTL8812BU/8822BU (AC1200) is the best value (dual-band 5 GHz + AP).
  Not a defect — hardware capability. There is intentionally no UI "Off" option; the CLI
  escape hatch is documented in `docs/user/usage.md`.
- **0153 admin status-poll fix** — OBSOLETE 2026-10-12: dropped at the pin
  bump to `web-888-20260927`; the polls it removed only existed in 0145's
  resynced admin.js, which is itself dropped (upstream now ships its own
  modernized admin stack). No `ADMIN: unknown command` spam is expected
  from the new admin.js (it never had those polls); confirm on hardware
  after the 2026.1012-1 deb lands.
- **PSKReporter UDP path untested** — the KiwiSDR cherry-pick batch touched
  this code; autorun is off on the development unit, so it has never
  exercised the path on hardware.
- **One transient masked-frame** was observed on the first waterfall
  websocket connect right after a deploy (not reproducible since) — watch.
- **WebSDR restart latency after Red Pitaya apps** — after an RF-active RP
  app releases the FPGA, websdr.bin needs ~33 s before the :8073 poll
  succeeds (FPGA re-init); expected behaviour, but it makes rapid
  round-trip switching slow.
- **Step-2 optional leftovers** (not blocking): IRQ arm/enable bit-field
  probing (stock does /dev/mem writes), XADC/temperature readout,
  waterfall decimate bits 26–31 live test, PPS circuit -EBUSY-without-fix
  semantics.
- **`ulpi-phy` NULL-deref on manual unbind** — writing
  `e0002000.phy0` to `/sys/bus/platform/drivers/ulpi-phy/unbind`
  (drivers/usb/phy/phy-ulpi.c, 6.12.100-web888) oopses in
  `ulpi_phy_remove+0xc/0x14` with `PC` reading from a NULL pointer at
  `Code: ... (e5930000)`. Reproduced live on 2026-08-19 during the
  USB-WiFi probe; the calling shell was killed but the system stayed
  up. The wedged driver state (platform device bound to a dead
  driver) delayed the subsequent `reboot` by ~10 minutes (normal
  boot is 29 s). The crash is unreachable through normal operation
  — no internal caller unbinds the PHY — so it is a known-bad-only
  path. The reporter of the bug is the chipidea/USB stack, not the
  ulpi-phy driver itself; the right fix is upstream in
  `drivers/usb/phy/phy-ulpi.c::ulpi_phy_remove` (NULL-check the
  `uphy` pointer or guard against uninstall-mid-use). Documented
  for the next time someone tries to hot-reset the USB controller
  via `unbind`/`bind`; prefer a clean reboot (or temporarily
  `echo suspend > /sys/bus/platform/devices/e0002000.usb/power/control`
  if a soft reset is needed).

## 5. QEMU test-environment limitations (not device defects)

These constrain what the pre-flash gate can cover:

- QEMU's xdevcfg model hard-hangs the guest on bitstream WRITE →
  `load-bitstream` runtime checks are hardware-only (host-side mocks
  cover the fail-closed paths).
- The vendored bare-metal PL test's RX frame-rate check is timing-sensitive:
  one 2026-10-31 run reported 24 frames/100 ms (and failed) while an immediate
  rerun and the subsequent full-system runs reported ~1190 and passed. Keep
  the check strict; rerun transient host-scheduling failures, but investigate
  rather than masking any repeatable under-count. This does not affect the
  separate in-kernel driver/web888d model results and is not hardware evidence.
- FSBL → U-Boot handoff is not emulatable on the **stock** QEMU gate →
  full-U-Boot SSBL chain is
  verified in QEMU only from U-Boot onward; the FSBL handoff is a
  hardware gate. The QEMU gate never executes the FSBL at all
  (`scripts/test-qemu.sh` direct-boots `output/u-boot.bin` via
  `-device loader`; the DDR controller is unmodeled), so the source-built
  FSBL (default since 2026-08-15) — ps7_init/DDR init, Si5351/MAC/GPIO
  hooks, and the boot.bin handoff — is verified by the hardware battery
  only (passed 2026-08-15, see the FSBL=source CHANGELOG entry). The
  pre-publish smoke jobs in the deb publisher workflows
  (`scripts/ci/qemu-smoke-deb.sh`, 2026-08-17) inherit this: a broken
  FSBL in those chains is caught on hardware only. Exception: the
  optional web888-ng-hw model gate (`scripts/test-zynqsdr-qemu.sh`)
  boots through the boot ROM since 2026-10-31 — it extracts the FSBL
  first stage from the image's BOOT.BIN and starts CPU0 at the reset
  vector (`-M web888,boot-mode=sd` + loader device), so the FSBL→SSBL
  handoff *is* exercised there (under the web888 machine's SLCR/DDR
  model, not the stock Zynq model's); the stock gate above is unchanged.
  The deb-packaged FSBL inside `web888-boot` still passes the smoke gate
  and is only caught on hardware.
- QEMU masks blank-PL AXI hangs (its Zynq model returns 0 for unmapped GP
  reads) — hardware does not; see `zynqsdr-port-notes.md` §11 for the
  load-bearing probe-must-not-touch-PL rule.

## 7. Fresh-flash boot failures: chronyd-restricted / noip-duc / frpc / networkd-wait-online (FIXED in build scripts, pending reflash)

Found on hardware 2026-08-18: three units in `systemctl --failed` on every
fresh flash — `chronyd-restricted.service` (wins a `Conflicts=` boot race
against chrony → NTP dead when it wins; fails itself because it cannot use
the image's SHM/PPS refclocks), `noip-duc.service` (web888-websdr Depends,
installed unconfigured), `systemd-networkd-wait-online.service` (networkd
enabled by Debian's preset but manages no links → ~2 min boot stall then
failure) — plus `frpc.service` crash-looping as `activating` (web888-websdr
Depends, unconfigured, RestartSec=5s keeps it out of --failed). Root cause:
the image ships an empty `/etc/machine-id`, so systemd's first-boot preset
pass force-enables every unit with an `[Install]` section regardless of what
the build enabled. Fixed in
`scripts/configure-rootfs.sh` (in-chroot disables +
`/etc/systemd/system-preset/80-web888.preset`), `install-debs-apt.sh` and
`install-websdr.sh` (noip-duc + frpc disables) with a QEMU regression check
in `scripts/qemu-verify-step35.sh` — see the 2026-08-18 CHANGELOG entries.
Follow-up same day: the preset was first shipped as `99-web888.preset`, but
systemd applies presets in lexicographic order with first match winning, so
`90-systemd.preset`'s `enable systemd-networkd{,-wait-online}` still beat it
and a fresh flash kept networkd enabled; renamed to `80-web888.preset` and
the QEMU check now asserts (any of the five printing `enabled` fails the
gate). Remove this section once a rebuilt image is flashed and
`systemctl --failed` comes back empty.
Hardware note (2026-10-31, Phase 1 kernel test, not a fresh-image flash):
`chrony-wait.service` timed out because all configured network time sources
had reachability 0 and GPS had no antenna. WebSDR/RP functional gates still
passed, but this run is not evidence that the fresh-image `systemctl
--failed` requirement is satisfied.

## 8. The board has no USB-A socket — only two Type-C ports, and adapter quality matters

The board physically has **two USB Type-C receptacles and no USB
Type-A connector at all**. One of the Type-C ports is the USB data
port (driven by `e0002000` / ULPI / SMSC USB3320, see
`docs/research/hardware-facts.md`); the other Type-C is **power-only**
(no USB data lines wired — it is only a 5 V charging input). Any
USB-A peripheral — including the RTL8188EUS WiFi dongle that
triggered the original 2026-08-19 investigation — therefore has to
go through a USB **Type-C→Type-A adapter** on the data Type-C. There
is no "direct USB-A plug" on this board.

Because the connector path always involves an adapter, **adapter
quality / power draw is the discriminating variable**. On the dev
unit, repeated on-device tests of the same RTL8188EUS dongle
(0bda:8179, high-speed, 480 Mb/s, `rtl8xxxu` driver) on the same
data Type-C port showed that **one** Type-C→Type-A adapter let it
enumerate and work fully (`rtl8xxxu` binds `rtlwifi/rtl8188eufw.bin`,
`wlan0` comes up, active scan finds APs), while a **different,
higher-power-draw** adapter prevented enumeration entirely (EHCI
`PORTSC` sweeps a 1-second state change with `CCS` (bit0) **0
throughout**; the 100 ms HUB debounce filter discards the brief
window, so **zero** `new XX-speed USB device` / descriptor /
disconnect lines are printed). No code or device-tree change was
needed either time — only the adapter was swapped.

### Evidence

- Same port, two adapters (the live-verified 2026-08-20 test):
  - **Adapter X (low-draw):** RTL8188EUS enumerates as `0bda:8179`
    high-speed, `rtl8xxxu` loads `rtlwifi/rtl8188eufw.bin`, `wlan0`
    is created, and an active scan returns APs — WiFi fully
    operational.
  - **Adapter Y (higher-draw):** `lsusb` shows only the root hub;
    the chipidea EHCI port sweeps `PORTSC` but `CCS` stays 0
    throughout the 1-second window, so the 100 ms HUB debounce
    filter discards it. No `new XX-speed USB device` / descriptor /
    disconnect lines. The host controller, SMSC USB3320 ULPI PHY,
    and driver stack are otherwise healthy — the same data port
    enumerates a Fanxiang U 盘 (0x058f:6387) as high-speed with a
    full descriptor dump when the test dongle is unplugged. The
    raw `lsusb`, `dmesg`, and `/sys/.../PORTSC` traces from the
    2026-08-19 failure investigation (under the now-superseded
    "direct USB-A VBUS inrush" framing) all still apply, verbatim —
    the diagnosis was wrong, not the measurements.
    Reference: `docs/dev/CHANGELOG.md` 2026-08-19 kernel/usb
    entry.
- The data Type-C port is single, fixed, and not multiplexed — only
  one Type-C on the chassis is wired to USB; **the other Type-C is
  power-only**. There is no second data port to fall back to.

### User-facing note

The hardware data path is fine — the chipidea USB host controller,
SMSC USB3320 ULPI PHY, drivers, kernel modules, and firmware are
all present and working. If a USB-A peripheral fails to enumerate
on the data Type-C port, the fix is to **swap to a different USB
Type-C→Type-A adapter** (low-draw preferred). Do **not** assume a
hardware fault on the board; do **not** keep retrying the same
adapter. A self-powered hub is still a valid belt-and-braces
workaround if no working adapter is available, but it is not the
required fix.

> **History note:** the earlier framing of this section (pre-2026-08-20,
> `git log docs/dev/KNOWN-ISSUES.md` shows the 2026-08-19 commits
> `85f762b`, `2b0a619`, `e8d5cd6`) described a "direct USB-A plug" and
> explained the working adapter as a contact-integrity fix on that
> non-existent plug. The underlying evidence — host controller /
> PHY / driver-stack health, an adapter that works — is still true;
> only the identifying hypothesis ("the USB-A plug is the marginal
> element") is wrong, because the board has no USB-A plug at all.
> The disciminating 2026-08-20 test is adapter-X vs adapter-Y on the
> **same** data Type-C: working vs failing with no other change.

## 9. Pin-bump image (websdr 2026.1012-1): no IP after hardware boot — RESOLVED 2026-10-19 (bad flash write)

Reported 2026-10-19: image built from branch `websdr-pin-bump-20260927`
(websdr pin 4dfecc46 + acarsdec split-out) flashes and boots on hardware
(image md5 verified, LEDs active) but the board never appears in
`arp-scan`. QEMU `uboot` gate passes — but QEMU cannot exercise Ethernet
(phy@1 vs QEMU phy@7 mismatch, no 24c64 EEPROM), so a hardware-only
network regression is invisible to the gate.

Statically ruled out (all byte-identical to the 2026-08-18 state or
provably non-network): boot.bin (FSBL+U-Boot), boot.scr/uEnv.txt/dtb,
kernel 6.12.100-10, `/etc` network config (ifupdown `eth0 dhcp` +
dhcpcd-base — dhclient was never installed), websdr.service ordering
(`Type=simple`, `After=network-online.target`), vendored FPGA
bitstreams, zynqsdr ioctl ABI (MODE_SET present in our driver), admin
`use_static=false` (netconfig helper only fires from the admin UI).
Image delta vs the last known-good flash is exactly web888-websdr
2026.730-11 → 2026.1012-1 plus the acarsdec package.

Bisect image built 2026-10-19 with `web888-websdr.service` **masked**
(single variable; QEMU gate re-passed) — **booted fine**, got DHCP
lease, SSH in. On-device findings: websdr.bin works perfectly when
started manually (prog_done=1, bitstream loaded, ACARS extension runs
the new `/usr/bin/acarsdec`, port 8073 listening, RSS 36 MB, no OOM);
unmasked websdr and rebooted — still boots fine. Successful-boot
timeline: growfs at ~9.5 s, DHCP lease at ~19 s, websdr starts ~25 s
(after the lease, `After=network-online.target`).

**websdr exonerated.** An 8-cycle warm-reboot loop with websdr enabled
passed 8/8 (~20 s to SSH each time). And the failing boot died before
the ~9.5 s growfs step (operator confirmed the failing card's partition
was NEVER expanded even after many power cycles → deterministic
per-flash failure, not a first-boot flake) — websdr wasn't even running
yet at that point.

Remaining suspects for the deterministic dead boot, in order:
1. **Bad flash write / marginal SD region** — the failing image and the
   working bisect image differ in rootfs layout; a bad NAND region or
   truncated write could corrupt ext4 blocks read before ~9.5 s
   (kernel boots — D2 went out — then userspace stalls on I/O).
2. Deterministic image-content bug in early boot (would have to be in
   the rootfs delta vs the bisect image, which is only the mask
   symlink — making this unlikely).

Debug image `output/web888-debian-uboot-debug-firstboot.img`
(2026-10-19, md5 `aa22ae8fcddc1733ccb02158e17f915d`) = pin-bump image
(websdr ENABLED, as the failing one) + blind-boot flight recorder
(`bootlog.service`, starts right after local-fs at ~12 s, appends
uptime/network/websdr/dmesg state every 3 s to
`/boot/firmware/bootlog.txt` on the FAT partition — readable from any
PC) + persistent journald (`/var/log/journal`). QEMU gate passed
(bootlog.service confirmed running at 12.2 s). Next: operator flashes
the debug image; if it boots, the original failure was media/write-
related; if it fails again, pull the card and read `bootlog.txt` +
journal from a PC.

**Resolution 2026-10-19:** operator flashed the debug image with
read-back verification (`head -c $(stat -c%s img) /dev/sdX | md5sum` ==
image md5) and the board booted perfectly — DHCP lease, SSH, websdr
running, prog_done=1, port 8073 up with all 4 DRM workers. Root cause
of the original dead card: **a bad flash write / marginal SD state**
(deterministic per-flash because the same corrupted blocks were hit on
every boot). websdr and the pin bump were never involved.
Countermeasures landed: `scripts/flash-image.sh` now always does a
read-back checksum verify after writing; the flight recorder is
committed as a reusable debug tool under `scripts/debug/`.

## 10. Pin-bump regressions in admin console: echo mojibake + missing TERM — FIXED 2026-10-20 (patches 0027/0028)

Found during hardware testing of branch `websdr-pin-bump-20260927`:
typing in the admin console displayed trailing garbage (`df` →
`dfÒà\±à\±Òà\±`) and `htop` failed with "Error opening terminal:
unknown", while commands still executed correctly.

Root cause of the mojibake (proven with an on-device instrumented
build logging hex dumps at the pty read/write points — the pty itself
was byte-clean): mongoose 7.14, pulled in by rebase patch 0144,
guards `mg_url_encode()` with `if (n + 4 >= len) return 0` — returning
0 and leaving the destination buffer UNTOUCHED when fewer than 4 bytes
remain at the current offset. `kiwi_str_encode()` sized its buffer
exact-fit (`slen*3+1`), so every 1-character payload (0+4 ≥ 4 — every
single-keypress console echo) returned raw heap garbage onto the
websocket. Random per session, 3–4 bytes, exactly matching the
observed symptoms. Fixed by `0027-str-encode-mongoose-guard-slack`
(buffer slack +4). Note the same latent bug exists for any exact-fit
caller; `kiwi_str_encode_static()` uses a 512-byte buffer and is safe
for realistic inputs.

The `htop` failure was independent: `console_task` execved the login
shell with a NULL envp (no `TERM`). Fixed by
`0028-console-child-term-env` (minimal env: `TERM=xterm-256color`,
`LANG`, `PATH`). Both verified on hardware 2026-10-20: exact character
echoes, `TERM=xterm-256color`, readline bracketed-paste active.

## 11. AIR band: Si5351 PLLB never locks on this unit's clone clock chip — graceful fallback shipped (patch 0029)

Found 2026-10-20: switching admin → AIR band at the bumped pin
(2026.1012-1) crash-looped websdr: `SYS_PANIC: "i2c si5351 ADC PLL
failed to lock"` (zynq/peri.cpp), systemd restart counter spinning.

**Final verdict (2026-10-20, after a day of on-device i2c
experiments): the PLLB of this unit's Si5351-compatible (clone) clock
chip is non-functional. AIR band with the new-pin 98.304/110.592 MHz
ADC clock profiles is not usable on this hardware; HF is unaffected.**

Evidence (all live on the device, websdr masked/unmasked, cold and
warm, POR through websdr-initialized states):

- PLLB never reached a verifiable lock: LOL_B (reg0 bit6) stuck at 1
  across every recipe tried — single-byte writes, burst writes, exact
  copy of PLLA's live working config into MSNB, VCO sweep
  a=25..32 (614–786 MHz), with/without PLLA locked, with the CLK0 mux
  held on PLLA (patch 0030 order), after warm reboots and after a
  15-minute+ full power discharge. PLLA locks reliably in the same
  sessions (LOL_A=0), same driver, same bus — the defect is
  PLLB-specific.
- Three apparent PLLB locks early in the investigation (config-copy
  test) could not be reproduced afterwards under any conditions and
  are treated as unreliable status-register readings (this clone's
  reg0 is quirky: SYS_INIT bit0 reads 1 permanently, bit7 toggles at
  ~4 Hz, reg183 reads 0xC0 instead of the datasheet's mandatory
  0bxx010010 pattern).
- websdr's own `Si5351::init()` programs PLLB to 800 MHz at every
  start; it never locks either — harmless because nothing routes a
  clock from PLLB except the new-pin airband path.
- Why it went unnoticed: PLLB was never exercised by any earlier
  firmware (old pins and the stock firmware kept the HF clock for
  airband and only swapped the FPGA bitstream). The new pin is the
  first software that needs PLLB on web-888; upstream developed it on
  RaspSDR hardware whose genuine Si5351 presumably locks fine.

Shipped behavior:

- `0029-airband-pllb-lock-fallback` — the lock-fail `sys_panic` is
  replaced by a logged warning + fallback to the nominal HF clock
  (PLLA 66.666 MHz) while still loading the vhf bitstream, i.e. the
  pre-bump airband behavior. No more crash loop; AIR band simply
  behaves like the old pin on this hardware.
- `0030-airband-mux-switch-after-lock` — programs PLLB with the CLK0
  mux still on PLLA and switches the mux only after lock (AN619's
  recommended order; adds `Si5351::set_pll_assignment()`). Kept as
  defensively correct ordering, but it does NOT make PLLB lock on
  this unit.

Operations notes:

- The admin UI manages `freq_offset` (98304 kHz for the 98.304
  profile) on BOTH toggle directions (admin.js `airband_switch_cb`);
  hand-editing `admin.json` `airband` without resetting
  `websdr.json` `freq_offset` leaves the UI frequency scale shifted
  by +98.304 MHz (HF signals under airband labels).

---

## 12. GPS time chain: no NMEA on the operator's board, and websdr.bin leaks gpsd clients

Observed 2026-10-31 on the operator's board (kernel `6.12.111-web888`, same
image layout as CI), while investigating "the clock stays at the image build
epoch" (fixed separately: the NTP pool is no longer `offline`, see CHANGELOG):

- **No data on the GPS UART.** With `gpsd` stopped, `/dev/ttyPS1` (9600 raw)
  returned **0 bytes in 6 s**; `/dev/ttyS1..S3` likewise 0 bytes.
  `ntpshmmon -n 2` (12 s) yields no samples even though the SysV SHM keys
  `NTP0..NTP4` exist and `gpsd` has them attached (`ipcs -m`, `nattch` 1-3).
  `/sys/class/pps/pps0/assert` is frozen at a single edge
  (`1776109376.312871994#1`), so there are no 1PPS interrupts either.
- **Consequence in chrony:** both `refclock SHM 0` and `refclock PPS /dev/pps0`
  sit at `#?` / Reach 0. `chronyd` *did* select GPS earlier — journal shows
  `Selected source GPS` on 2026-10-20 — so the software path has worked on
  this board before.
- **The admin UI is misleading.** KiwiSDR `/status` reports
  `gps=(0.000000, 0.000000)` (no fix) while `gps_good=19` / `fixes=8` remain
  non-zero: those are cumulative counters from the earlier session, not live
  state. A healthy-looking UI is therefore not evidence of a fix.
- **`websdr.bin` leaks gpsd subscribers.** After a `systemctl restart gpsd`,
  `ss -tn | grep :2947` reaches **134 ESTAB** within seconds, nearly all owned
  by `websdr.bin` (pid holds many client sockets). `gpsd` then logs
  `Client ::1 connect on fd N -no subscriber slots available` every ~5 s and
  new consumers (including `python` probes) get **no JSON at all**, only the
  `DEVICES` banner if a slot happens to free up. Restarting `gpsd` clears it
  temporarily; the flood returns immediately.

Next steps: (a) check the GPS antenna/module power and UART wiring on the
board — with no NMEA bytes at all this is hardware-side until proven
otherwise; (b) treat `websdr.bin`'s gpsd connect loop as a vendor-binary
defect (watch the socket count after a fix returns — with a live fix the
client may settle to one connection); (c) do **not** rely on the UI's
`gps_good`/`fixes` counters as a health signal, and do not build alerts on
them.

## 13. APT repo transport lives on a GitHub-managed certificate; a stalled renewal takes every install down

Incident 2026-11-14 → 2026-11-17; monitor added 2026-11-17.

The GitHub-Pages-managed Let's Encrypt certificate for
`web888.steamedfish.org` (issued 2026-08-16) expired at
`Nov 14 13:37:49 2026 GMT` and was never renewed. Every device's
`apt update` then produced, for three days:

```
Err:2 https://web888.steamedfish.org/apt ./ InRelease
  SSL connection failed: error:0A000086:SSL routines::certificate verify failed / Success [IP: 185.199.111.153 443]
...
Warning: Failed to fetch https://web888.steamedfish.org/apt/./InRelease  SSL connection failed ...
```

The first report came from a user. Everything else was healthy at the same
time: the same `apt update` fetched TUNA and `cdn-aws.debian.org` over HTTPS
(so clock/NTP and the CA store were fine), DNS resolved to the four Pages
edges with a Let's Encrypt-permitting CAA record, and the site itself
answered 200 over `http://` with a valid signed `InRelease`.

Three properties made this both invisible and total:

- **No transport monitoring.** The deb workflows curl `apt/InRelease` only
  in their own preflight, i.e. only when a build runs. Fixed in the same
  change: `monitor-apt-repo.yml` + `scripts/ci/check-apt-health.sh`
  (`docs/dev/github-ci-apt-repo.md` §12) — daily TLS-chain, expiry-window,
  `InRelease`-signature and `Packages.gz`-hash probe, opening (and later
  closing) one tracking issue.
- **Enforce HTTPS was off**, so `http://` served unredirected: clients got a
  hard TLS error instead of a redirect, and nothing downgraded to http.
- **The `github.io` "fallback" is not one.** With a custom domain
  configured, `steamedfish.github.io/web888-debian/...` 301s to the custom
  domain (to `http://` while Enforce HTTPS is off), so both documented URLs
  fail together.

Residual risk the monitor does not remove: TLS for the repo is owned
end-to-end by GitHub's Pages certificate flow, and a stalled renewal is
cleared only by a manual custom-domain re-save
(`docs/dev/github-ci-apt-repo.md` §2.3). Why the 2026-11 renewal stalled is
not observable from outside, so treat "renewal can stall silently" as the
standing property, not a one-off. Fronting the hostname with a proxy that
owns its certificate (the apex `steamedfish.org` already runs on Cloudflare)
is the structural alternative — tracked in `TODO.md`.

Interim workaround while a certificate is invalid (keeps GPG verification,
which is the real trust anchor; do not disable peer verification):

```sh
sed -i 's#https://web888.steamedfish.org#http://web888.steamedfish.org#' \
  /etc/apt/sources.list.d/web888.list
apt update
```

## 14. Admin-websocket reconnect churn SEGVs websdr in `_CreateTask` (pre-existing coroutine race)

Found 2026-12-05 while soak-testing the mongoose 7.24 upgrade with
`scripts/test-websocket-frames.py` (4 admin websocket clients + one
open/auth/abrupt-close churn connection every 2 s). After ~20–30 minutes of
churn the web-server thread dies with `SIGSEGV`; `systemd` restarts the
service (`Restart=always`, restart counter 1). The crash is **not** a
mongoose 7.14→7.24 regression — it reproduces identically on the pre-upgrade
7.14 binary (verified on hardware 2026-12-05: SEGV at 30:53 uptime with the
old binary, 30:02/21 min-of-churn with the new one).

Core-dump analysis (armhf core + `websdr.dbg`, built-in gdb on the unit):

```
#0 pthread_setname_np () from libc.so.6              <- SIGSEGV
#1 _CreateTask (entry=rx_stream_tramp, name="admin[00]", priority=50)
     at support/coroutines.cpp:261                   <- pthread_setname_np(current_task->pthread, name)
#2 rx_server_websocket (WS_MODE_ALLOC) at rx/rx_server.cpp:665
#3 websocket_request at web/web.cpp:782
#4 mg_call (MG_EV_WS_MSG) -> mg_ws_cb -> iolog -> read_conn -> mg_mgr_poll -> web_server
```

`Tasks[]` slot 2 held `name="admin[00]"` but `pthread == NULL`, i.e.
`pthread_setname_np()` was called with an invalid handle. `support/
coroutines.cpp` has two defects on this path:

1. `pthread_create()`'s return value is ignored, and
2. the `Tasks[]` slot is initialised outside `task_lock` (`memset` + field
   writes after the slot-search unlock) and `pthread_setname_np()` runs in
   the **creating** thread after `pthread_create()`.

If the new task exits immediately (a churned admin connection is already
kicked), `TaskCleanup` clears `entry`, another `CreateTask()` can recycle the
slot and `memset()` it — zeroing `pthread` — before the creator reaches
`pthread_setname_np()`, which then dereferences NULL. Both binaries are
affected because the coroutine layer is Debian/Web-888 port code, untouched
by the mongoose upgrade.

Normal use is not affected (a browser does not open/abandon 900 admin
websockets in 30 minutes); the pre-7.24 soak (`scripts/test-websocket-frames.py`)
never exercised this before because it only ran for 90 s.

Fix sketch (separate change, needs its own verification): check
`pthread_create()`'s result and skip/undo the slot on failure; move the
thread name into the `Task` struct and have `ThreadEntry` call
`pthread_setname_np(pthread_self(), ...)` before the task can exit, or hold
`task_lock` across initialisation. Re-run the churn soak for ≥45 min after.
