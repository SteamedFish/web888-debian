# TODO — web888-debian

Open work items. For defects/limitations see
[`KNOWN-ISSUES.md`](KNOWN-ISSUES.md); for what already works see the
feature list below and the repo-root README. All changes must be recorded
in [`CHANGELOG.md`](CHANGELOG.md) (see AGENTS.md).

## Hardware gates (pending board access)

- [ ] **GPS time chain on the operator board** — GPS UART `/dev/ttyPS1`
      returns 0 bytes and `/dev/pps0` has a single frozen assert, so both
      chrony refclocks are dead and only NTP keeps the clock sane
      (KNOWN-ISSUES §12). Next: verify antenna/fix at the hardware level, then
      re-check `ntpshmmon` + `chronyc sources` for a live GPS source and whether
      `websdr.bin` stops its gpsd connect flood once a fix exists.
- [ ] **Fresh-image hardware validation** — one reflash of the current CI
      image covers all pending hardware gates at once: `systemctl --failed`
      must come back empty (KNOWN-ISSUES §7: first-boot preset fix +
      `80-web888.preset` rename pending reflash verification), the ext4
      /boot layout must boot on hardware (CI QEMU gates pass; the FSBL
      handoff is QEMU-unreachable, KNOWN-ISSUES §5), and the reboot-loop +
      websdr E2E gates (`scripts/hw-test/hw-reboot-loop.sh`,
      `ws-e2e.py`) should then be re-run on the fresh image. While on the
      device, also check the 0153 fix (KNOWN-ISSUES §4: no 1 Hz
      `ADMIN: unknown command` spam with an admin status tab open), the
      KNOWN-ISSUES §8 powered-hub USB-WiFi rerun, and the ARP-flux fix
      (CHANGELOG 2026-08-23): confirm `70-web888-arp-flux.conf` lands and a
      **no-cable boot** brings wlan0 up via `ifup@wlan0` alone (~2 s to
      associate, ~8 s to lease) and stays pingable/mDNS-resolvable with eth0
      never linking.
- [ ] **Admin-console DUC + reverse-proxy live verification** — offline
      gates done (helper unit tests, real `frpc verify`, deb build, QEMU
      boot); still needs one hardware pass: submit the DUC form with real
      No-IP credentials (expect "DUC started successfully" +
      `noip-duc.service` active + the record actually updated), and
      register the reverse proxy (default `proxy.rx-888.com` with a
      vendor user key, or a local `frps` round trip: proxy_server → host
      IP, expect the subdomain URL to serve the receiver). Then check
      `systemctl is-enabled noip-duc frpc` survives a reboot.

## KiwiSDR upstream alignment (step 5)

- [ ] Optional, if their value case materialises: ipset blacklist,
      kiwi_output_chars console rework
- [ ] Fresh port of 0119-kiwi-ft8-freq-sort onto the new ft8_lib-based
      decoder (dropped at the 2026-10-12 pin bump; approach: pre-sort
      decode candidates by frequency before the decode loop)
- Cherry-pick surface otherwise exhausted as of KiwiSDR v1.902 (incl.
  post-v1.902 fixes through 0153); re-checked 2026-10-12 against
  KiwiSDR master `3b570602` — only Kiwi-hardware FPGA bitstreams
  changed, nothing applicable. Web-888 (RaspSDR/server) pin bumped
  2026-10-12 to master `4dfecc46` (2026-09-27) — see
  `web888-kiwisdr-cherry-pick-plan.md` and `config/websdr/cherry-picks/`

## web888-ng evaluation and optional integration

- [x] **Phase 1: validate and improve our own stack** — COMPLETE 2026-10-31:
      used web888-ng as behavioural/reference evidence, reused the
      web888-ng-hw QEMU model, fixed S1, and replaced the temporary external
      consumer experiment with focused project-owned runtime assertions. See
      `zynqsdr-abi-validation.md` and `web888-ng-integration-plan.md`.
  - [x] Pin and reuse the web888-ng-hw QEMU 11.1.2 machine/PL model with full
        provenance; bare-metal model gate passes all 12 checks.
  - [x] Lock all 15 stock ioctls, four packed structs and the WF flag against
        the vendored web888-ng-hw UAPI on host and armhf; consolidate consumers
        on one header and add the static-checks CI workflow.
  - [x] Fix the evidence-backed S1 RX/WF rearm consumer-offset defect and add
        deterministic model regression tests; fixed-driver positive control
        and pre-S1 negative control both passed in the full-system model.
  - [x] Boot our Debian kernel/rootfs on that model and pass smoke, rearm and
        the project-owned datapath tool: strict 12-channel I/Q framing and
        statistics, full RX ring wrap, armed retune, WF mode/parameter changes,
        and simultaneous RX/WF0/WF1 streaming. No external server is required.
  - [x] Repeat the S1 rearm and expanded portable smoke corpus on hardware;
        GET_STATS rejection, AD8370/MODE_SET boundaries, concurrent reads and
        50 arm/disarm cycles passed with the installed `6.12.111-2` kernel.
  - [x] Record the earlier optional web888d model/hardware interoperability
        result as historical evidence only. Current validation uses no
        web888d binary, `/ws` client, UI, Node/pnpm or Rust; product integration
        remains Phase 2.
- [x] **Phase 2 (gated by Phase 1): optional web888d mode** — COMPLETE
      2026-11-01 as a local, apt-only implementation with the requested
      hardware matrix. Channelizer and open-VHF modes remain unsupported;
      broader RF/concurrency/soak rollout work is not claimed.
  - [x] Build default-off `web888-web888d` and pinned `web888-ng-bitstream`
        debs; run web888d as a dedicated non-root user with no capabilities or
        xdevcfg access, and keep mutable config service-writable across upgrades.
  - [x] Add three-way switching plus exact-digest experimental open-HF selection
        for web888d and WebSDR. Stock stays default; consent, immutable snapshots,
        fail-before-stop validation and all selector/mode fixtures pass (47/47).
  - [x] Add pinned-pair upstream tracking and optional APT publication with
        collision/provenance guards and no image-build dispatch; local actionlint,
        upstream fixtures, live pin check and trigger-path drift gates pass.
  - [x] On hardware, verified default-off installation, stock-HF web888d and
        return to WebSDR, both experimental open-HF combinations, immutable
        snapshot behavior, service conflicts, non-root/device permissions,
        admin config writes, HPSDR IQ with zero sequence gaps, and RP transition.
        Evidence: `web888-ng-integration-plan.md` §8.
  - [ ] Re-evaluate the web888-ng-hw stock bitstreams before moving off 0.3.0:
        v0.5.0 changed `websdr_hf/vhf.bit` with no stated functional change,
        and v0.6.0 drops them entirely (channelizer-only). The watcher now
        skips such releases; an A/B on the stock HF/VHF receive path (noise
        floor, images, ADC clock) is required first.

## Red Pitaya follow-ups

- [ ] U2: upstream userspace cherry-picks survey (pavel-demin 2024-12 →
      now, via `config/redpitaya/patches/`)
- [ ] U3: Vivado 2023.1 bitstream rebuild evaluation (needs operator
      approval for the system-level Vivado install)
- [ ] U4: FT8/WSPR digi apps (separate deb if demand)
- [ ] U5: watch `RaspSDR/red-pitaya-notes` for vendor updates

## Source-built FSBL (de-blob the boot chain)

- [x] **F1: build the FSBL from source instead of reusing the stock binary.**
      DONE 2026-08-15 via the extraction path in
      `docs/dev/fsbl-source-build-plan.md` (Tasks 1-4+6): vendored
      embeddedsw @ `xilinx_v2023.1` + RaspSDR hooks, ps7_init extracted
      from the stock binary (21/21 arrays byte-verified);
      `FSBL=source` is the default in `scripts/build-bootbin.sh`
      (`FSBL=stock` = escape hatch). Hardware-verified 2026-08-15
      (MAC == EEPROM, MIO49/MIO10 driven per hooks, WebSDR streaming,
      memtester 350M clean, dmesg clean).
- [ ] Optional provenance pass only (plan Task 5): generate `ps7_init.c/h`
      + BSP tree with Vivado 2023.1 HSI and byte-compare against the
      extraction; shares the system-level Vivado install with U3 (needs
      operator approval). The extraction path shipped and is
      hardware-verified — this is nice-to-have provenance, not a gate.

## Distribution

- [x] Push the project repository to GitHub (done:
      <https://github.com/SteamedFish/web888-debian>)
- [x] GitHub Actions: build/publish flashable images via Releases
      (`build-image.yml`, live 2026-08-17; auto-refreshed by every deb
      publish, permalink `/releases/latest/download/web888-debian-uboot.img.xz`)
- [x] GitHub Actions: build Debian packages, maintain an APT repository
      for updates without reflashing — live 2026-08-16 (workflow set +
      third-party packaging + gh-pages flat repo at
      `web888.steamedfish.org/apt`; image build consuming the repo and the
      pre-publish QEMU smoke gates for kernel/boot debs landed 2026-08-17).
      Setup/architecture: `docs/dev/github-ci-apt-repo.md`
- [ ] `web888-repo` keyring/sources deb (ships the APT-repo pubkey +
      sources.list as a package instead of baking them into the image)
- [x] Daily APT-repo transport monitor — added 2026-11-17 after the
      GitHub-Pages certificate outage (`monitor-apt-repo.yml`,
      `scripts/ci/check-apt-health.sh`; `KNOWN-ISSUES.md` §13,
      `docs/dev/github-ci-apt-repo.md` §12)
- [ ] Move `web888.steamedfish.org` behind a proxy that manages its own
      certificate (Cloudflare orange-cloud; the apex `steamedfish.org`
      already runs there) so the APT repo no longer depends on GitHub Pages
      certificate renewal — decide before the next certificate expiry window
      (`KNOWN-ISSUES.md` §13)

---

## Completed feature set

Everything below is implemented and verified (QEMU gate minimum; most
items also verified on hardware). Historical process detail lives on the
pre-cleanup archive branch.

- **Debian boot (step 1)** — standard Debian trixie armhf from the TF
  card: debootstrap rootfs on ext4, repacked boot.bin (source-built FSBL
  + bootgen), ifupdown DHCP, openssh, first-boot growfs
  (growpart + `x-systemd.growfs`), QEMU gate before every flash. (The
  busybox initramfs switch_root stage belongs to the stub rollback chain;
  the U-Boot chain boots the ext4 rootfs directly.)
- **mDNS discovery** — avahi-daemon + libnss-mdns on the image; the device
  advertises and resolves as `web888.local` (IPv4 + IPv6). Verified on
  hardware including across a reboot; MAC-prefix scanning remains the
  fallback.
- **Memory/flash optimisations (step 1.5)** — zram swap (lzo-rle, 100 %
  RAM) via zram-tools, log2ram + journald cap, IO scheduler `none` for
  the TF card, ondemand cpufreq with tunables + user-switchable governor
  (`/etc/default/web888-cpufreq`).
- **SDR drivers (step 2)** — `xilinx_devcfg` forward-ported from
  Xilinx v2016.4 (`/dev/xdevcfg` FPGA loading) and new `zynqsdr` driver
  (full 15-ioctl ABI, bus-master DMA data plane, zero-PL-MMIO probe)
  in `config/kernel/`; live ADC data verified on hardware.
- **WebSDR on Debian (step 3/3.5)** — `web888-websdr` deb (bit-
  reproducible): systemd hardening, XDG paths, no version check,
  bitstream-only update path, gpsd+chrony GPS plumbing, interfaces.d
  network writer via sudo root helpers, sudo poweroff, openssh-server,
  nft/iptables support; audio + waterfall verified end-to-end on
  hardware; Leaflet bundled locally (no CDN).
- **Admin-console DUC + reverse proxy (2026-08-30)** — the Network tab's
  No-IP DUC and FRP reverse-proxy forms wired to the packaged
  `noip-duc`/`frpc` via the `web888-duc`/`web888-frpc` root helpers
  (patch 0024; sudoers + two-phase systemd-run apply, services stay off
  until first configure). Helper unit tests (`scripts/test-duc-frpc-helpers.sh`),
  real `frpc verify`, deb build, rootfs step-3.5 checks and the QEMU
  uboot boot gate pass; on-device live verification with real No-IP
  credentials / an frps round trip is tracked under Hardware gates.
- **KiwiSDR upstream alignment (step 5)** — cherry-picks through 0153
  (`config/websdr/cherry-picks/`, incl. security fixes), mongoose
  5.6→7.14 wholesale upgrade (B.1), admin stack re-sync to KiwiSDR
  v1.902 (B.2); each batch built + deployed + hardware-verified.
- [x] Mongoose 7.14 → 7.24 security upgrade (WebSocket frame/continuation
      validation, HTTP header-table bounds, optional-TLS fixes) — patch 0144
      regenerated for 7.24, armhf build + hardware frame/protocol tests pass
      (2026-12-05). Record: `mongoose-7.24-upgrade-plan.md` §10.
- [ ] Coroutine-layer thread-create race (`KNOWN-ISSUES.md` §14): admin-websocket
      reconnect churn SEGVs `_CreateTask` after ~20–30 min (pre-existing on 7.14
      and 7.24). Fix `support/coroutines.cpp` (check `pthread_create` result,
      initialise the `Tasks[]` slot under `task_lock`, set the thread name from
      `ThreadEntry`), then re-run the ≥45 min churn soak.
- **Red Pitaya coexistence (step 4)** — `web888-redpitaya` deb:
  4 vendored bitstreams + source-built apps (sdr_receiver,
  sdr_receiver_hpsdr, sdr_transceiver_wide, si5351-init), `web888-mode`
  runtime switching (websdr ↔ RP apps), hpsdr discovery/streaming/ATT
  verified, Si5351 reset handling verified; crash-loop guards in the
  systemd template. Round-trip gate ×10 + 1 h soak passed on hardware
  (2026-08-07).
- **Debian-source kernel + full U-Boot (step 6)** — host-built pinned
  kernel deb `6.12.118-web888` (Debian linux-source-6.12 + armmp config
  + Web-888 drivers + ULPI patch, lean config default), full U-Boot
  v2026.10 as SSBL behind the source-built FSBL; boot.scr/uEnv.txt/dtb
  on the FAT firmware partition (`/boot/firmware`), kernel ext4-loaded
  from the rootfs `/boot/zImage` symlink; QEMU gates passed, hardware
  smoke/E2E/round-trip/reboot-loop passed on the dev unit.
  `build-all.sh` defaults to this chain
  (`CHAIN=uboot`); `CHAIN=stub KERNEL=6.6` keeps the stub-SSBL +
  linux-xlnx 6.6 chain buildable as rollback.
  U-Boot plants the factory MAC from the board EEPROM into `ethaddr`
  before ethernet probes (register-level read — the r1p10 cdns driver's
  multi-message read is broken by the HOLD-bit erratum; see CHANGELOG
  2026-08-10).
- **Bootloader as a deb (`web888-boot`)** — FSBL + U-Boot + boot.scr +
  uEnv.txt + web888.dtb payload (`/usr/lib/web888-boot/`), pre-publish
  QEMU smoke gate in CI, published on the APT repo; on-device upgrades
  via apt (postinst does temp-file+sync+rename onto the vfat
  /boot/firmware, keeps one `.bak`, never touches uEnv.txt, refuses
  non-Zynq payloads and non-`d00dfeed` dtbs). Verified: postinst
  dry-run matrix, QEMU boot of the exact deb boot.bin, on-device
  postinst execution, fresh-flash hardware boot (2026-08-18).
- **CI distribution** — GitHub Actions builds every deb (kernel, websdr,
  redpitaya, boot, third-party), publishes the signed flat APT repo on
  gh-pages + auto-refreshed flashable-image Releases, with daily
  upstream/dependency watches; see `docs/dev/github-ci-apt-repo.md`.
