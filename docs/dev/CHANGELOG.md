# Changelog — web888-debian

All notable changes to this project are recorded here, newest first.
This log starts at the first public release; earlier history is preserved
on the pre-cleanup archive branch (see AGENTS.md).

Format: `## [version/date] — title`, then grouped bullet entries
(Added / Changed / Fixed / Removed). Every PR, commit series, or
behaviour-affecting change MUST add an entry here (see AGENTS.md —
this is a hard project rule).

## [2026-12-05] — web888-ng-bitstream 0.3.0-2: reproducible debs, guard-safe rebuilds

### Fixed
- The first rebuild of the bitstream package since its 2026-11-01 release hit
  `guard-apt-publish`'s collision check: same filename
  `web888-ng-bitstream_0.3.0-1_all.deb`, different sha256
  (`4ad0308…` published vs `41bf5e1…` incoming, payload files byte-identical).
  Cause: the 0.3.0-1 deb was built **before its own changelog date**
  (built 05:37 +0800, entry dated 12:00 +0800), so `dpkg-deb`'s
  `min(mtime, SOURCE_DATE_EPOCH)` clamp never applied and the archive kept the
  build clock; every rebuild therefore produced different bytes.
- `scripts/build-web888-ng-bitstream-deb.sh` now stamps the whole staged tree
  with the changelog timestamp, exports `SOURCE_DATE_EPOCH` into the chroot
  (the ar member mtimes need it), and **fails loudly** when the newest
  changelog entry is dated in the future — that is the case which silently
  produces irreproducible archives. Two consecutive local builds now yield the
  same sha256 (`333de96…`), and a future-dated entry is rejected with an
  actionable message.
- Debian revision bumped to `0.3.0-2` (changelog entry back-dated to the build
  day) to publish the normalized build; the payload is unchanged (pinned
  v0.3.0 bitstreams, same `SHA256SUMS`/`wns.txt`/licence, per-file hashes
  verified equal to the published package). Guard replayed locally against a
  repo holding 0.3.0-1: exit 0, 0.3.0-2 passes to publish.
- Same latent trap remains in `build-web888d-deb.sh` (its 0.6.0-1 was also
  built before its changelog date); the next input change there will collide
  the same way and needs the same treatment plus a revision bump.

## [2026-12-05] — CI: web888-ng pin dispatch had no Contents permission

### Fixed
- `upstream-watch.yml`'s `web888-ng-rebuild` job (added in `c4c9c1c`,
  2026-11-01) declared only `permissions: actions: write`. Job-level
  `permissions:` replaces the workflow-level block, and
  `POST /repos/{owner}/{repo}/dispatches` requires **Contents: write**, so the
  token got `gh: Resource not accessible by integration (HTTP 403)` and the
  `web888-ng-pin-updated` dispatch never reached `build-web888d-deb.yml`.
  The job now declares `contents: write` (and drops the unused `actions: write`).
  The `actions: write   # publish job fires repository_dispatch` comments in the
  five publisher workflows were corrected to name the real requirement; those
  workflows already grant `contents: write`, which is why they were unaffected.

## [2026-12-05] — CI: bitstream build authenticates its GitHub API calls

### Fixed
- `build-web888d-deb.yml`'s `build-bitstream` job failed in 8m32s at
  `==> resolving v0.3.0 release assets` with a bare `curl: (22) ... 403`.
  `scripts/build-web888-ng-bitstream-deb.sh` queried
  `api.github.com/repos/jeskko/web888-ng-hw/releases/tags/v0.3.0` anonymously;
  shared runner IPs exhaust the anonymous 60 req/h limit (and some networks
  get a blanket 403), so the lookup died before any asset was fetched.
  The job now passes `GITHUB_TOKEN`, and the script sends it on both the API
  lookup and the release-asset downloads (`Accept: application/octet-stream`
  against the API asset endpoint needs the header too). A non-2xx answer now
  prints the HTTP status and GitHub's error body (plus a `GITHUB_TOKEN` hint
  when unauthenticated) instead of surfacing only curl's exit code.
  Verified locally: anonymous and token paths both resolve the release,
  pinned SHA256 checks still pass, and HTTP 401/404 paths print their bodies.

## [2026-12-05] — Admin status/console label: "Debian", not "Alpine"

### Fixed
- Patch `0031-admin-status-debian-label` replaces the two user-visible OS
  labels the upstream Kiwi/modern-admin JS still hardcodes as "Alpine": the
  System-status line (`Alpine 13.8, DNA: …`) and the Console page header
  (`Open an Alpine Linux shell…`). The version numbers already came from
  `/etc/debian_version`; only the distro name was wrong. Hard-refresh the
  admin page after upgrading (the JS is embedded in `websdr.bin`).

## [2026-12-05] — WebSDR: mongoose 7.14 → 7.24 security upgrade

### Changed
- Cherry-pick `0144-kiwi-mongoose-7.14-upgrade.patch` now carries upstream
  **mongoose 7.24** (tag `7.24`, commit `91b87a6bd8568f101680d4fc0db3d8773f74eb6c`,
  tarball SHA256 `0b21cc2ac2a094600d58f2bd20d42aa21ce88375adefc32af481fe89997285fb`)
  instead of 7.14, with the KiwiSDR local delta re-applied. This brings the
  WebSocket frame-offset (`CVE-2025-51495`), continuation-sequencing / masking
  (`CVE-2026-106024`) and HTTP header-table bounds (`CVE-2026-141510`) fixes to
  the public :8073 listener. TLS fixes only matter with `use_ssl=true`;
  built-in TCP/IP CVEs do not apply (`MG_ENABLE_TCPIP=0` on Unix).
- 7.24 API adaptations: `struct mg_addr` address bytes live under `.addr`
  (`web/web_server.cpp` call sites updated); the BearSSL `muladd` parameter
  named `B` was renamed to `src` (clashes with `types.h`'s `#define B`);
  `mg_log_level` keeps the 7.14 `MG_LL_INFO` default under `KIWISDR` (7.24
  raised it to DEBUG and logged every accepted connection).
- `web_util.cpp`'s `mg_response_complete()` no longer writes the removed
  `is_resp` field: 7.24 tracks the in-progress marker in `c->pfn_data`, which
  the existing zero-length `mg_http_printf_chunk()` already clears.
- Patch `0148` is unchanged and still applies (the 7.24 epoll branch keeps its
  `"socket error 2"` label).

### Added
- `scripts/test-websocket-protocol.py` — client-side WebSocket/HTTP robustness
  probe for the paths fixed in 7.18/7.24 (fragment/continuation sequencing,
  control frames between fragments, client masking/length validation, header
  table overflow, duplicate Content-Length, chunked and multipart bodies).
  Complements `scripts/test-websocket-frames.py` (server→client integrity).

### Fixed
- Admin/HTTP connections no longer emit the new 7.24 `MG_DEBUG` accept/close
  log lines (log level pinned to the pre-upgrade default).

### Notes
- Assessment, conflict map and the full implementation record:
  `docs/dev/mongoose-7.24-upgrade-plan.md` (§10). Hardware gate: deb installed
  and frame/protocol tests pass on 192.168.27.5; operator sign-off still
  required before the public mirror.

## [2026-12-05] — Kernel 6.12.118-1 (security-only DSA); web888d 0.21.0; hw-pin watcher skip

### Changed
- Bumped the Debian-source kernel pin from `6.12.113-1` to **`6.12.118-1`**
  (DSA-6652-1 plus the intervening trixie security updates). Unlike earlier
  point releases this one is **security-archive-only** (the main pool still
  carries `6.12.117-1`), so `scripts/build-kernel-6.12.sh` now also tries
  `deb.debian.org/debian-security` and snapshot's `debian-security` archive;
  `KSNAP` = `20261122T200302Z` from that archive's `first_seen`. Config,
  driver patches and packaging are unchanged.
- Bumped the optional `web888-web888d` pin to **0.21.0** (tag commit
  `ced28e27…`, tarball SHA256 `9e79581a…`, package version `0.21.0-1`) and
  refreshed `debian/control`/`copyright` to the new provenance. The
  web888-ng-hw pin stays at **0.3.0**: v0.6.0 ships only channelizer
  bitstreams and drops the stock ones.
- `scripts/build-web888d.sh`'s static-binary sentinel now checks
  `readelf -d` for absence of `NEEDED` instead of matching the literal
  `statically linked` string, which current Rust musl output renders as
  `static-pie linked`.

### Fixed
- `scripts/ci/check-web888-ng-upstream.sh --full-pin` no longer fails the
  whole run when the newest web888-ng-hw release lacks the stock
  `websdr_hf/vhf.bit` assets. That side is now skipped with a
  `::warning::` (naming the release, missing assets, current pin and the
  newest release that still shipped them), while the independent web888d
  side still advances; genuine fetch/hash errors still exit 1. Adds four
  fixture cases (11/11 pass) and fixes a latent bug where non-skip
  `--full-pin` failures were swallowed.
- `docs/dev/kernel-update-sop.md` documents the security-archive fetch path
  and corrects the `/dev/zynqsdr` note: its minor is dynamic
  (`MISC_DYNAMIC_MINOR`), observed `10:257`, not a fixed `10:258`.

### Verified
- Kernel build 45m58s: `linux-image-6.12.118-web888_6.12.118-1web888_armhf.deb`
  (SHA256 `c36b8e48…`) + `zImage-6.12.118-web888` (SHA256 `5202414f…`),
  config contract OK, 1348 modules, gzip-extractable zImage, both
  `xilinx_devcfg`/`zynqsdr` modules present.
- QEMU pre-publish smoke passed (`web888 login:`), then hardware: the dev
  unit rebooted into `6.12.118-web888` in 15 s, no failed units, WebSDR
  :8073 200, `/dev/xdevcfg` 240:0, `/dev/zynqsdr` 10:257, ondemand governor,
  empty `journalctl -b -p err`; 6.12.113 remains installed and
  `/boot/zImage.prev` for rollback.
- web888d: official chroot deb SHA256 `3dc6e920…` installed over 0.6.0,
  `web888d --version` = 0.21.0; `web888-mode web888d` served :8073 (200,
  zynqsdr signature `0xaa55020c`, 12 RX / 2 WF, HPSDR :1024), then switched
  back to `web888-mode websdr` (200). Pre-existing non-fatal warnings:
  unprivileged `gps: /dev/ttyPS1: Permission denied` (board has no NMEA) and
  `ext_clk: Operation not permitted`.

### Notes
- Upstream policy from 2026-12-05: only releases/tags already on upstream
  master are candidates; develop-only work (KiwiSDR v1.903 line) is not.

## [2026-11-17] — APT repo transport monitor; Pages certificate outage recorded

### Added
- `scripts/ci/check-apt-health.sh` + `.github/workflows/monitor-apt-repo.yml`:
  a daily probe of the published repo that reports every fault it finds —
  TLS chain against the system trust store plus a 14-day pre-expiry window,
  `InRelease` signature against `apt/pubkey.asc`, and `Packages.gz`
  SHA256/size against `InRelease`. On failure the workflow opens one
  `APT repo unhealthy: <url>` issue (or comments on the open one) and closes
  it again on recovery; the target URL is overridable with the
  `WEB888_APT_URL` repository variable. No `push` trigger, so the
  `check-trigger-paths.sh` push-paths gate stays valid.

### Fixed
- Made the 2026-11-14 outage detectable and documented: the GitHub-Pages
  certificate for `web888.steamedfish.org` expired unrenewed and every
  device's `apt update` failed TLS verification for three days with no alarm
  anywhere (`KNOWN-ISSUES.md` §13). `docs/dev/github-ci-apt-repo.md` now
  carries the certificate-lifecycle runbook (§2.3) and the monitor design
  (§12), and states that the `github.io` URL is not an independent fallback
  while a custom domain is configured — Pages 301s it to the custom domain
  (to `http://` while Enforce HTTPS is off), so both URLs die together.

### Verified
- `bash scripts/ci/check-apt-health.sh` against the live repo exits 1 with
  `FAIL: TLS chain does NOT verify … verify error:num=10:certificate has
  expired` while checks 2–3 pass on the same content (signature valid,
  `Packages.gz` hash matches) — i.e. the outage is transport-only.
- Success and tamper paths exercised against a local `http://` mirror of the
  published files: unmodified content → `RESULT: healthy`, exit 0; a single
  appended byte in `Packages.gz` → hash/size mismatch, exit 1. `bash -n`,
  `shellcheck -S error` clean; workflow YAML parses.

## [2026-11-01] — Kernel 6.12.113 fixes CVE-2026-98432; U-Boot re-audited

### Fixed
- Bumped the Debian-source kernel pin from 6.12.111-1 to 6.12.113-1, the
  first trixie release carrying the IPv4 TCP `ireq_opt`/`inet_opt` RCU-delay
  fix for CVE-2026-98432 (DSA-6568-1). The source contains the two
  `kfree_rcu(..., rcu)` calls in `net/ipv4/af_inet.c` and
  `net/ipv4/tcp_ipv4.c`; normal IPv4 TCP was exposed and is now fixed.
- `scripts/build-kernel-6.12.sh` now refuses to reuse a source tree whose
  top-level Makefile version differs from `KVER`, preventing a pin bump from
  silently rebuilding the previous kernel.
- Fixed the optional web888d/bitstream CI package sanity step: it parsed
  `dpkg-deb --info` output whose control fields carry a leading space, so
  both successful builds failed at the field check. It now reads fields with
  `dpkg-deb --field` and asserts the expected `armhf`/`all` architecture.

### Changed
- Re-audited U-Boot upstream: v2026.10 remains the newest stable release and
  is already pinned; the board already reports
  `2026.10-g5508406582f6-dirty`. Stale v2026.07/6.12.100 documentation was
  corrected. The one post-v2026.10 BMP CVE is unreachable because
  `CONFIG_VIDEO` is disabled.

### Verified
- Built `linux-image-6.12.113-web888_6.12.113-1web888_armhf.deb` (SHA256
  `78be246803d1a78003882d55f099ad50e0589d25a85cfe1a02cfd041ff145edc`),
  booted its rebuilt image through the stock QEMU gate to `web888 login:`,
  installed it on the board, and rebooted. The board reports
  `6.12.113-web888`, `/boot/zImage.prev` points at 6.12.111, all zynqsdr
  hardware smoke and rearm checks pass, WebSDR returns `E2E_OK`, and
  `systemctl --failed` is empty.
- This security update intentionally refreshes the image Release after the
  new kernel and boot debs reach the APT repository; it is not a package-only
  rollout.

## [2026-11-01] — Package-only CI rollouts without an image Release

### Added
- A HEAD commit message containing `[no image]` now suppresses only the
  image build/release path: deb workflows still build and publish their APT
  packages, while the push-triggered image run and its `debs-published`
  follow-up are skipped. `workflow_dispatch` on `build-image` remains the
  explicit override.

## [2026-11-01] — Optional web888d packages and explicit FPGA selection

### Added
- Added source-built, default-off `web888-web888d` and pinned
  `web888-ng-bitstream` packages. web888d runs as a dedicated non-root user
  with no capabilities or `/dev/xdevcfg` access; a separate root oneshot PL
  unit loads the selected bitstream and waits for `prog_done`. Mutable configuration
  is owned by the service user so admin saves and upgrades work without making
  the rest of `/etc` writable.
- Added `web888-fpga-select` and third-mode `web888-mode` switching. Stock HF
  remains the default. The open-HF profile requires both `--experimental` and
  root-owned consent for the exact SHA256, then loads a root-owned snapshot so
  an apt upgrade cannot silently change the selected FPGA. Selection and
  digest validation happen before the running stack is stopped; every PL load
  remains stop-before-start. Unsupported channelizer and open-VHF combinations
  are not exposed as modes.
- Added pinned-pair upstream release tracking, reproducible optional deb
  workflows and APT collision/provenance guards. These optional packages are
  excluded from the image package list and never emit `debs-published`, so
  their builds and APT updates do not trigger image builds.

### Verified
- On hardware, default-off installation preserved stock WebSDR and missing
  experimental consent failed without stopping it. Stock-HF web888d passed
  HTTPS, protocol-2 audio/waterfall and HPSDR P1 IQ (1145 packets, zero gaps)
  as a zero-capability non-root daemon; both open-HF combinations also passed
  real data checks. RP `sdr_receiver` returned 65536 live bytes. Final stock
  WebSDR restoration passed `E2E_OK`; details are in
  `web888-ng-integration-plan.md` §8.
- Fixed two hardware-discovered PL-unit sandbox defects: moved loading out of
  the daemon's device-confined unit into a separate root oneshot, and allowed
  its `/run/lock` directory under `ProtectSystem=strict`. The daemon still has
  no xdevcfg allowance.

## [2026-10-31] — chrony: NTP pool is no longer `offline` (no-RTC clocks never synced)

### Fixed
- `scripts/configure-rootfs.sh` wrote `pool pool.ntp.org iburst offline`,
  inherited verbatim from the Red Pitaya stock config. chrony's `offline`
  keyword is an *administrative* flag (same as `chronyc offline`), not a
  "poll only when a route exists" hint — it is never cleared automatically, so
  the pool never polled at all. On a board with no RTC and no GPS fix (no
  antenna) that left the clock pinned to the image build epoch: observed on
  the operator's board after a re-flash, clock read 2026-04-14 while Debian
  signature checks reported `Not live until 2026-10-31T13:23:48Z`, breaking
  `apt` and every TLS client. The pool is now unconditionally online; the
  GPS/PPS refclocks keep winning on their own when the antenna has a fix.
  chrony-wait is already disabled by `80-web888.preset`, so an unreachable
  pool at cold start cannot delay boot — chronyd just retries with backoff.
- Verified on device: after clearing the flag, `chronyc sources` selects an
  NTP server (`^*`, sub-ms offset) within seconds. GPS state on the same board
  at the time: `/dev/ttyPS1` produced 0 bytes, `/dev/pps0` assert frozen at one
  edge, gpsd `TPV` mode 0 and KiwiSDR `/status` `gps=(0.000000, 0.000000)` —
  i.e. no fix, so NTP is currently the only working source. (KiwiSDR's
  `gps_good=19` / `fixes=8` counters are cumulative from an earlier session,
  not evidence of a live fix.)

## [2026-10-31] — Replace web888d runtime tests with focused driver checks

### Changed
- Replaced the optional web888d runtime dependency with the libc-only
  `scripts/hw-test/zynqsdr-datapath.c` model gate: strict per-channel I/Q
  framing and statistics, complete RX ring wrap, armed RX retune, continuous
  and one-shot WF parameter changes, and simultaneous RX/WF0/WF1 streaming.
  Extended portable hardware smoke with GET_STATS rejection and
  AD8370/MODE_SET boundary coverage.
- Removed the web888d `/ws` client and UI fixture from the normal gates. The
  historical interoperability result remains documented, but current
  local/CI validation needs no web888d binary, Node/pnpm, Rust or UI build.

## [2026-10-31] — Phase 1 hardware validation completed

### Added
- Installed the QEMU-tested `6.12.111-2` kernel on the operator's board,
  rebooted, and verified the running `zynqsdr.ko.xz` hash matched the tested
  package. Hardware smoke and RX/WF0/WF1 rearm passed. The pinned web888d
  then passed HTTP and `/ws` against the in-kernel driver (174 audio frames,
  7 narrow WF lines, pong), using `--bitstream none` and no devcfg write.
- WebSDR returned after web888d with `E2E_OK`; one `sdr_receiver` round trip
  returned 65536 live TCP1001 bytes (73.105% nonzero, stdev 18976.35), then
  returned to WebSDR with another `E2E_OK`. Phase 1 is therefore complete;
  Phase 2 has not been started or authorised. The board had no antenna, so
  these are ABI/stream/mode results, not RF-level assertions. A separate
  `chrony-wait` timeout caused by unreachable NTP sources is documented and
  is not claimed as a fresh-image `systemctl --failed` pass.

## [2026-10-31] — Minimize web888d validation dependencies

### Changed
- The opt-in web888d ABI/data-path gate now defaults to the tiny local
  `scripts/hw-test/web888d-test-ui/` HTTP fixture instead of requiring the
  upstream Preact UI and its Node/pnpm build. `WEB888D_UI_DIR` remains an
  optional override. HTTP readiness, independent `/ws` audio/waterfall
  validation, model-tone assertions and all driver coverage are unchanged;
  no upstream UI code is vendored.

## [2026-10-31] — Full-system zynqsdr model and web888d validation

### Added
- The complete web888-model gate now builds fresh host/armhf test tools into
  `work/qemu-web888/tools/`, boots the assembled Debian image through its
  BOOT.BIN/FSBL, and passes the full smoke and RX/WF0/WF1 rearm corpus. The
  opt-in web888d lane then passes HTTP and real `/ws` audio/waterfall data;
  the final run received 584 audio frames and 7 narrow WF lines and located
  the model tone 0.25 bins from 10 MHz. A snapshot-boot negative control with
  the pre-S1 module produced the expected RX=131072 and WF=16384 stale-ring
  failures, proving the regression test rejects the old driver. Evidence and
  the remaining hardware gate are recorded in `zynqsdr-abi-validation.md`.

### Fixed
- The host-side smoke/rearm launcher now actually applies its documented
  `changeme` default when `ZYNQSDR_SSH_PASS` is unset, instead of silently
  falling back to interactive ssh. The smoke test's failed-rmmod check now
  accepts any non-negative RX byte count on the live model (the helper returns
  bytes, not ioctl status), removing a timing-dependent false failure.
- web888d guest startup backgrounds only the daemon (with stdin closed), so
  ssh returns instead of waiting on the whole background command list. HTTP
  status expansion is correctly guest-side, and startup/log/WebSocket ssh
  wrappers use kill-after timeouts so a failed model run cannot hang forever.

## [2026-10-31] — Fresh local WebSDR install without third-party artifacts

### Fixed
- `scripts/install-websdr.sh` no longer exits under `set -e`/`pipefail` when
  the optional `output/thirdparty/` directory does not exist. A fresh local
  build can install WebSDR and resolve its dependencies from the configured
  APT repositories; a locally built acarsdec deb is still staged when present.

## [2026-10-31] — Boot the web888 QEMU system gate through the boot ROM

### Fixed
- `scripts/test-zynqsdr-qemu.sh` system mode booted `-M web888` with only the
  SD drive: the machine never got a kernel/dtb/FSBL, so the full-system run
  sat at a blank serial (one NIC warning) until killed. It now implements the
  upstream `--bootrom` flow (`work/upstream/web888-ng-hw/emu/run.sh`): sfdisk
  finds the image's first-partition offset, mcopy pulls `BOOT.BIN` from the
  FAT (from `output/web888-debian-uboot.img`, so the gate verifies the
  assembled chain — not `output/fsbl`), the Zynq boot header (`XNLX` magic at
  0x24; first-stage offset/length at 0x30/0x34) yields the FSBL, and QEMU
  starts with `-M web888,boot-mode=sd` plus
  `-device loader,file=<fsbl>,addr=0x0,force-raw=on` (snapshot stays on).
  Extraction scratch is the bounded `work/qemu-web888/bootrom` dir, removed by
  the EXIT trap; `sfdisk`/`mcopy`/`python3` become system-mode prerequisites
  and are reported as optional deps by `scripts/env-setup.sh`
  (`docs/dev/building.md` documents the flow).

## [2026-10-31] — web888d /ws data-path proof in the QEMU consumer check

### Added
- `scripts/hw-test/web888d-ws-check.py`: stdlib-only WebSocket protocol-2
  client (fresh GPL-2.0-or-later implementation of the wire facts, attributed
  to the pinned web888-ng v0.6.0 `crates/web/src/proto.rs` and
  `crates/web/tests/session.rs`, cross-checked against the local checkout).
  It proves real data flow through an independent stock-ABI consumer: RFC 6455
  101 handshake with `Sec-WebSocket-Accept` on `/ws`, masked client frames,
  ping/pong and close handling, fragmentation reassembly, protocol-2 text
  control (hello proto2 / backend zynqsdr / audio_rate 12000, state, lease
  granted) and binary streams — audio kind 1 (`<BBHII f`, n=240 @ 12 kHz,
  finite RSSI, increasing seq) and waterfall kind 2 (`<BBHI d d f f d`,
  256 bins). `--check-model-tone` additionally asserts the QEMU model's
  deterministic 10 MHz tone (df=117.1875 Hz, strongest narrow-view bin within
  one bin of centre; stale/default full-view frames excluded); without the
  flag it can smoke any web888d instance (e.g. the `sim` backend on the host,
  another port). Verified against the fixed binary's `sim` backend under
  qemu-user (175 audio frames, 7 narrow WF lines, pong OK; model-tone flag
  correctly rejects the non-zynqsdr backend).
- The opt-in `WEB888D` lane in `scripts/test-zynqsdr-qemu.sh` now runs this
  check on the guest's python3 (piped to `python3 -` over ssh, bounded by
  `timeout 180` on both ends) after HTTP-ready and before stopping web888d,
  failing the lane with the existing guest-log dump on error.

### Changed
- Docs: `building.md` and `zynqsdr-abi-validation.md` describe the data-path
  proof and keep the explicit scope (QEMU model only — no hardware, no
  web888d product-integration claim); `protocol-api.md` gains a sourced
  web888d protocol-2 `/ws` subsection distinct from the stock Kiwi protocol;
  `TODO.md` and `web888-ng-integration-plan.md` record the model-side
  evidence with the hardware gate still open.

## [2026-10-31] — Optional web888d consumer check in the QEMU system test

### Added
- `scripts/test-zynqsdr-qemu.sh` gained an opt-in independent stock-ABI
  consumer check: with `WEB888D=<abs-or-repo-path-to-binary>` and the
  required `WEB888D_UI_DIR` set, the script copies the pinned upstream
  web888-ng `web888d` and its UI into a guest scratch dir after the normal
  smoke+rearm, stops `web888-websdr.service`, starts
  `web888d serve --backend zynqsdr --bitstream none --no-hpsdr --no-tls
  --http 127.0.0.1:8073`, polls the guest-local HTTP endpoint until ready,
  requires the process to stay alive with no fatal log line, then stops it.
  Fully optional (default behaviour unchanged; `--baremetal-only` ignores
  both variables); no service, package or default mode is added, and the
  guest is still booted with snapshot writes. This validates that an
  unmodified stock-ABI consumer starts against the in-kernel zynqsdr driver
  under the QEMU PL model — it is not hardware verification and not a
  web888d product-integration claim. Usage documented in
  `docs/dev/building.md` and `docs/dev/zynqsdr-abi-validation.md`.

## [2026-10-31] — Lock the zynqsdr ABI and fix stream rearm

### Added
- `config/kernel/zynqsdr_uapi.h` is the single stock-UAPI definition shared by
  the driver and userspace tests. Host/armhf ABI locks pin all 15 ioctls, four
  packed layouts and the WF flag against a hash-pinned, unmodified
  web888-ng-hw v0.3.0 reference header with full provenance and attribution.
- `zynqsdr-rearm-test` and the shared QEMU host/guest launcher add strict
  deterministic RX/WF rearm regression coverage. The validation matrix and
  remaining runtime unknowns are recorded in `zynqsdr-abi-validation.md`.
- `static-checks.yml` adds fast CI for trigger drift, ABI locks, shell/Python
  syntax and armhf hardware-test compilation.

### Fixed
- S1: every successful `RX_START`/`WF_START` rearm now resets that stream's
  consumer offset after MMIO/arm succeeds, preventing stale ring-tail reads by
  independent stock-ABI consumers such as web888d. The driver and regression
  test build cleanly; full-system model, old-driver negative control and
  hardware gates remain pending and are not claimed as verified.

## [2026-10-31] — Check optional web888 QEMU host dependencies

### Added
- `scripts/env-setup.sh` now reports `ninja`, `pkg-config` and `libslirp`
  needed by the optional web888 QEMU model build without making them mandatory
  for the base image toolchain.

## [2026-10-31] — CI trigger drift gate and image checksums

### Added
- `scripts/ci/check-trigger-paths.sh` compares the five deb publishers'
  `push.paths` union with `scripts/ci/deb-trigger-paths.txt` in both directions;
  its fixture test proves that both a missing and an extra pattern fail.
- Image releases now include `SHA256SUMS` for the compressed flash image.

## [2026-10-31] — Reuse the web888-ng-hw QEMU PL model

### Added
- `resources/qemu-web888/`: byte-for-byte vendored Web-888 machine/PL model and
  bare-metal test from jeskko/web888-ng-hw v0.3.0, retaining upstream licences
  and recording the exact commit, tarball SHA-256 and modification list.
- `scripts/build-qemu-web888.sh`: pinned, checksum-verified QEMU 11.1.2
  arm-softmmu build under `work/qemu-web888/`, without replacing system QEMU.
- `scripts/test-zynqsdr-qemu.sh`: bare-metal model gate plus a separate full
  Debian system-test path for our kernel/dtb/rootfs and `zynqsdr` tests.
  The bare-metal gate passes all 12 checks locally; full system and hardware
  validation remain pending. The existing stock `scripts/test-qemu.sh` gate is
  unchanged, and the model never emulates or permits `/dev/xdevcfg` writes.
  Usage and model limitations are documented in `docs/dev/building.md`.

## [2026-10-31] — Plan web888-ng validation and optional web888d integration

### Added
- `docs/dev/web888-ng-integration-plan.md`: a planning-only, two-phase route.
  Phase 1 uses web888-ng as independent `zynqsdr` ABI evidence, a second
  userspace test workload and a possible QEMU FPGA model to improve our driver
  and regression infrastructure. Phase 2, gated by Phase 1, adds web888d as an
  experimental, default-off HF server option with three-way runtime switching
  and verified return to WebSDR. No implementation or release is authorised by
  the plan. Indexed in `docs/dev/README.md` and tracked in `docs/dev/TODO.md`.

## [2026-10-21] — CI: age-aware APT repo retention

### Changed
- `scripts/ci/update-apt-repo.sh`: pruning is now two-dimensional — keep the
  `KEEP_VERSIONS` (4) newest versions per package **plus every version first
  published within `KEEP_DAYS` (90) days**. First-seen dates are tracked in
  `apt/version-dates.txt` on gh-pages (committed alongside `Packages`;
  bootstrap stamps all pre-existing debs with today's date, so nothing is
  pruned for one full window). Age is the proxy for "has users" — GitHub
  Pages serves no download statistics, and a user can only be running a
  recently-published version. Old versions stay fetchable for debugging;
  every version also remains rebuildable from git (changelog version + pins).
  Editing this script triggers no rebuilds: it is in no workflow's
  push.paths nor preflight hash inputs — the next publish picks it up.
  Verified locally with stubbed dpkg-scanpackages/apt-ftparchive/gpg against
  both prune-by-age and keep-young scenarios. Docs: `github-ci-apt-repo.md` §7.

## [2026-10-20] — CI: keep image releases that have downloads

### Changed
- `build-image.yml` release pruning: previously hard-deleted every `img-*`
  release beyond the newest 5 — a busy publish day (kernel + boot + websdr
  in sequence) wiped ALL history, leaving users who flashed an older image
  with nothing to debug against. New policy: the newest 5 always stay;
  beyond those, only releases with **zero asset downloads** are pruned —
  anything a user ever downloaded is kept. Fail-safe: if the download
  count can't be determined (API error / schema change), the release is
  kept. Note: already-pruned releases are unrecoverable (tags were cleaned
  too); historical images can still be rebuilt from git.

## [2026-10-20] — CI: finish the Node 20 deprecation sweep

### Changed
- Follow-up to the v4→v5 action bump: `actions/download-artifact@v5` and
  `actions/upload-artifact@v5` still declared `runs.using: node20`, as did
  `crazy-max/ghaction-import-gpg@v6`, `dorny/paths-filter@v3` and
  `hendrikmuhs/ccache-action@v1.2` (the floating v1.2 tag points at a stale
  release). Bumped to download-artifact@v7, upload-artifact@v7,
  ghaction-import-gpg@v7, paths-filter@v4 and ccache-action@v1.2.24 — all
  `node24`; `actions/checkout@v5` was already node24. Inputs used
  (name/path/retention-days, gpg keys, filters, max-size/key) are stable
  across these majors. Verified each action.yml's `runs.using` upstream.

## [2026-10-20] — CI: smoke gates survive the kernel publish window

### Fixed
- `scripts/install-debs-apt.sh` + `scripts/ci/qemu-smoke-deb.sh`: on a
  kernel pin bump, every deb publisher's QEMU smoke gate hard-failed with
  "Unable to locate package linux-image-<new>" — the baseline image build
  apt-installs the pinned kernel from the *published* repo, but that deb
  only appears once `build-kernel-deb` finishes (~1-2 h). The smoke gate
  now exports `WEB888_KERNEL_FALLBACK=latest`, letting the baseline ride
  on the newest published kernel as a boot vehicle (loud warning; the deb
  under test is overlaid afterwards, coverage unchanged). Without the
  opt-in, `install-debs-apt.sh` fails loudly — release image builds can
  never silently ship a stale kernel. Docs: `github-ci-apt-repo.md` §1.

## [2026-10-20] — upstream version bumps: kernel 6.12.111, U-Boot v2026.10, websdr 6445a00

- **Kernel**: pin `6.12.100-1` → `6.12.111-1` (`KVER`/`KREV`/`KSNAP` in
  `build-kernel-6.12.sh`; snapshot timestamp refreshed for the new
  version). Local build verified: DTB drift check identical, deb
  installed into rootfs with `zImage.prev` rollback chain kept.
- **U-Boot**: pin `v2026.07` → `v2026.10` (commit `55084065`). Both
  board patches (dts Makefile, EEPROM MAC) apply cleanly; QEMU gate
  passed (`U-Boot 2026.10-dirty` → boot.scr → login prompt).
  `web888-boot` deb bumped to `2026.10-1`.
- **websdr**: upstream pin `4dfecc46` → `6445a00` (master 2026-10-18,
  4 commits: Super NR denoising with rx/super_nr FFTW DSP, FST4W spots
  to WSPRnet, native updater tests). Patches 0001/0004 regenerated
  against the new pin (upstream added super_nr CMake wiring and an
  updater `fail_reason` block); series re-verified with strict
  `git apply` (66/66, zero fuzz) after catching a wrong-base rebase
  (ambiguous tag/branch `base` refname in the scratch repo replayed the
  series onto the OLD pin — see the REBASE WARNING comment in
  `config/websdr/debian-patches-series`).
- **Fixed** latent version-glob bugs: `install-kernel-deb.sh`,
  `build-boot-deb.sh` and `install-boot-deb.sh` picked debs by lexical
  order (`100` < `111`, `2026.07` < `2026.10`) — all now derive the
  expected version from the corresponding pin/changelog.

## [2026-10-20] — pin-bump hardware testing: console echo garbage + TERM fixed

- **CI**: bumped `actions/checkout`, `upload-artifact`,
  `download-artifact` v4 → v5 (Node.js 20 deprecation — GitHub
  runners now force Node 24; v4 still works but warns on every job).
- **CI kernel fetch**: `build-kernel-6.12.sh` now falls back to
  `snapshot.debian.org` (pinned `KSNAP` timestamp) when the pinned
  `linux_${KVER}-${KREV}` files have been dropped from the live pool —
  6.12.100-1 vanished after 6.12.101+ landed and broke `build-kernel-deb`
  with a curl 404. `docs/dev/kernel-update-sop.md` documents refreshing
  `KSNAP` together with `KVER`/`KREV`.

### Fixed

- **`configure-rootfs.sh` safeguard**: reinstall sudo with `--force-confmiss`
  + `visudo -c` when `/etc/sudoers` is absent — guards against out-of-band
  conffile deletion (happened once to the local `work/rootfs`; GitHub
  release images verified unaffected).


- **AIR band toggle crash-looped websdr** (`SYS_PANIC: i2c si5351
  ADC PLL failed to lock`, systemd restart loop): root cause is
  hardware, not software — this unit's Si5351 is a clone part whose
  PLLB never locks under any programming recipe (verified with a day
  of on-device i2c experiments; KNOWN-ISSUES §11 and
  docs/research/hardware-facts.md carry the full evidence). The new
  pin is the first firmware that ever exercises PLLB on web-888, so
  the defect was invisible before. Patch 0029 replaces the panic with
  a logged fallback to the nominal HF clock + vhf bitstream (pre-bump
  airband behavior — no more crash loop). Patch 0030 (program PLLB
  before switching the mux to it, per AN619) is kept as defensively
  correct ordering but does not make PLLB lock on this unit.

- **Admin console echoed single characters as mojibake** (`df` displayed
  as `dfÒà\±à\±…`) — root-caused with an on-device instrumented build
  (`CONSOLE-DBG` read/write hex dumps in `ui/admin.cpp`): the pty layer
  was clean; the corruption was in `kiwi_str_encode()`. Mongoose 7.14
  (pulled in by patch 0144) guards `mg_url_encode()` with
  `if (n + 4 >= len) return 0`, leaving the destination buffer UNTOUCHED
  when fewer than 4 bytes remain. `kiwi_str_encode()` sized its buffer
  exact-fit (`slen*3+1`), so every 1-character payload (0+4 ≥ 4) — i.e.
  every single-keypress console echo — returned 4 bytes of raw heap
  garbage straight onto the websocket. New patch
  `0027-str-encode-mongoose-guard-slack` gives the guard its 4 bytes of
  slack. Verified on hardware: `console_c2w` frames now carry the exact
  typed characters.
- **Admin console full-screen programs failed** (`htop`:
  "Error opening terminal: unknown") — `console_task` execved the shell
  with a NULL envp, so no `TERM`. New patch
  `0028-console-child-term-env` passes a minimal environment
  (`TERM=xterm-256color`, `LANG`, `PATH`). Verified: `echo $TERM` →
  `xterm-256color`, readline bracketed-paste sequences active.

## [2026-10-19] — pin-bump hardware testing: admin console fix + updater disabled

### Fixed

- **Admin console rendered URL-encoded text** (e.g.
  `CONSOLE%3a%20open%20connection%0a...`) — regression carried by patch
  `0022-console-no-double-decode`: written for the old pin where
  `kiwi_output_chars()` pre-decoded the text (so `no_decode:true`
  prevented a double decode), but the new pin rewrote the console path
  and `kiwi_output_msg()` is now the ONLY decode. Patch dropped from
  the series; console verified working on hardware. The '%'-safety
  fixes 0020/0021 remain and keep shell output containing '%' safe
  through the single decode.

### Added

- **Patch 0026: stock online updater disabled on Debian** — the new
  pin's Update tab (release channel / auto download / auto install)
  drives an updater that unzips upstream releases into
  `/media/mmcblk0p1` — a plain rootfs directory on Debian, not the FAT
  partition — and then reboots the board. `update_start()` now returns
  early on Debian and the admin Update tab shows an apt-managed notice
  instead. Verified on hardware ("UPDATE: Debian-managed system,
  built-in updater disabled" in the log).

## [2026-10-19] — pin-bump no-IP investigation: resolved (bad flash write)

### Fixed

- **KNOWN-ISSUES #9 resolved** — the pin-bump image's dead boot was
  caused by a bad flash write / marginal SD state, not by the image:
  the debug image (identical config + flight recorder) booted perfectly
  once the flash was verified by read-back checksum. websdr exonerated
  by live debugging (healthy manual start, 8/8 warm-reboot loop,
  starts only after the DHCP lease).

### Added

- **`scripts/flash-image.sh` read-back verify** — after writing, the
  card is read back and its checksum compared against the image; a
  mismatch aborts with an error. Catches silently truncated/corrupted
  writes on the spot.
- **`scripts/debug/bootlog.sh` + `bootlog.service`** — blind-boot
  flight recorder (logs uptime/eth0/websdr/dmesg every 3 s to
  `/boot/firmware/bootlog.txt` on the FAT partition, readable from any
  PC). Not shipped in images; install manually when debugging a blind
  boot (see `docs/user/troubleshooting.md` §1).

## [2026-10-19] — pin-bump no-IP investigation: websdr exonerated

### Changed

- **KNOWN-ISSUES #9** — the pin-bump image's dead boot is deterministic
  per-flash and dies before the ~9.5 s growfs step; websdr.bin was
  exonerated by live hardware debugging (manual start healthy, 8/8
  warm-reboot loop with websdr enabled, starts only after the DHCP
  lease). Leading suspect is now a bad flash write / marginal SD
  region. Debug image with a blind-boot flight recorder
  (`bootlog.service` → `/boot/firmware/bootlog.txt`) + persistent
  journald built for the next flash attempt.

## [2026-10-12] — policy: GitHub pushes require testing first (real users)

### Changed

- **AGENTS.md git workflow** — the project now has real users. Pushing to
  the public GitHub mirror now requires proper testing (QEMU gate +
  operator hardware verification) and an explicit operator go-ahead;
  agents must never push to GitHub on their own initiative.

## [2026-10-12] — websdr upstream pin bump: web-888-20260609 → master 2026-09-27

### Changed

- **`config/websdr/upstream.pin`** — RaspSDR/server `68a64e1b`
  (tag `web-888-20260609`) → `4dfecc46` (master, 2026-09-27; 187 commits,
  includes post-tag fixes past `web-888-20260919`). New submodule
  `externals/acarsdec` pinned; other submodules unchanged.
- **Quilt series rebased** onto the new pin: 18 patches regenerated
  (`config/websdr/patches/` + `config/websdr/cherry-picks/`). Notable:
  - `0144-kiwi-mongoose-7.14-upgrade` — web.cpp resolved by 3-way merge,
    keeping upstream's new HTTP gzip (zlib) on the 7.14 compat API;
    web_server.cpp merged manually (NATIVE_HARNESS blocks re-inserted).
  - `0149-kiwi-rx-snr-port` / `0150` — admin.js hunks re-based onto
    upstream's modernized admin.js (new markup style; hourly SNR UI kept).
  - `0131` FT8 VUHF/QO-100 freqs re-ported to the new `ft8_arun_proto[]`
    table; `0137` DRM-kick guard re-inserted into the rewritten
    `ft8_autorun()`; `0130` PSKReporter retargeted to its new path
    (`extensions/FT8/PSKReporter.cpp`).
- **Dropped patches** (obsolete at the new pin; reasons in
  `debian-patches-series` + `cherry-picks.manifest` + `PROVENANCE.md`):
  `0145-kiwi-admin-resync` (upstream now ships its own modernized admin
  stack carrying our fork deltas), `0146` (folded into the 0144 rebase),
  `0153` (its target polls never existed upstream),
  `0119-kiwi-ft8-freq-sort` (decoder rewritten on ft8_lib; fresh port
  tracked in TODO).

### Added

- **New upstream extensions**: ACARS (VHF aircraft datalink), AIS,
  space_weather, FST4W; FT8 decoder rewritten on ft8_lib (FFTW);
  Bayesian CW skimmer; modernized admin UI; HTTP gzip.
- **`packaging/acarsdec`** — new third-party package (upstream
  f00b4r0/acarsdec v4.6; Debian trixie ships none). Minimal build: only
  the libsndfile raw-PCM stdin frontend, all SDR/audio/network backends
  disabled (runtime dep: libsndfile1). Wired into `upstream-watch.yml` /
  `build-thirdparty-debs.yml` / `check-upstream.sh` /
  `build-thirdparty-deb.sh` / `deb-trigger-paths.txt` /
  `deps-snapshot.conf` for automatic upstream tracking. The websdr deb no
  longer ships the vendored helper: `ACARSDEC_BIN` is `/usr/bin/acarsdec`
  (0001) and the ACARS extension passes vanilla raw-stdin args (new patch
  `0025-acarsdec-external`); `acarsdec` is a hard Depends. The upstream
  submodule pin (0b7ba27b) is v4.6 + one sdrplay commit, so decoder
  behaviour is unchanged.
- KiwiSDR upstream re-checked (`c40ecb47` v1.902 → `3b570602`): nothing
  to cherry-pick (only Kiwi-hardware FPGA bitstream binaries changed).



### Added

- **`docs/research/hardware-facts.md`** — live-verified dongle facts (best-value
  chip class, USB 2.0 ceiling, AP support).

### Changed

- **README (en + zh-CN)** — state that this port backports the latest upstream
  KiwiSDR features and bug fixes (the stock Web-888 software is maintained, but
  not very actively), as a headline feature.
- **Documentation conciseness pass** — README (en + zh-CN) and all `docs/user/`
  docs trimmed, dev material relocated, user-meaningless `live-verified <date>`
  stamps and stale migration dates removed. Both README languages kept in sync.
  - **README** rewritten user-forward and much shorter: boot-chain minutiae,
    cherry-pick counts, postinst/hook internals and QEMU mechanics dropped or
    delegated to dev docs; the dongle recommendation and the "no USB-A socket"
    note condensed to one line each.
  - **`docs/user/building.md` → `docs/dev/building.md`** (it was 100% developer
    content — boot chains, knobs, QEMU gates, manual per-step builds). Links in
    README (en/zh), `flashing.md` and `docs/user/README.md` updated; indexed in
    `docs/dev/README.md`.
  - **`docs/user/usage.md`** — removed stale dates (`2026-08-16`/`2026-08-15`/
    `2026-08-24`), the kernel-SOP pointer, and the device-internal EEPROM
    `refclock=` write-up (address/offset, MIO lines: developer material already
    in `docs/research/hardware-facts.md`); replaced by a short user note.
  - **`docs/user/quick-reference.md`** — condensed USB-adapter note; dropped the
    `test-qemu.sh` build step from the user boot-failure fix.
  - **`docs/user/troubleshooting.md`** — removed the stale GPS date + CHANGELOG
    pointer, the `armbian-optimizations.md` pointer, the developer device-tree
    rebuild procedure and `zynqsdr-smoke` QEMU detail.
  - **`docs/user/flashing.md`** — added the prebuilt-image download path
    (GitHub Releases, `xz -d`); dropped kernel-postinst hook names and the
    maintainer SOP pointer from the user update flow.
- **README (en + zh-CN), `docs/user/usage.md`, `docs/user/quick-reference.md`,
  `docs/user/troubleshooting.md`, `docs/dev/KNOWN-ISSUES.md`** — record that the
  image has been running for weeks on real hardware with the documented features
  verified stable, and add USB WiFi dongle guidance: several dongles tested and
  all worked; an RTL8812BU/8822BU (AC1200) is the best value (dual-band 5 GHz +
  AP), faster cards only exceed the USB 2.0 port bandwidth, and cheaper ones
  underperform in low signal / may lack 5 GHz or AP.

## [2026-08-30] — websdr: admin-console DUC (No-IP) and reverse-proxy (frpc) wired up on Debian

### Added

- **Admin-console Dynamic DNS and reverse-proxy support** (websdr
  2026.730-11): the Network tab's stock `noip2` DUC and `frpc`
  reverse-proxy forms now drive the packaged `noip-duc` / `frpc`
  services (installed-but-disabled placeholders until now). New quilt
  patch `0024-duc-frpc-debian.patch` routes the DUC form's
  `/usr/bin/noip2 -C` + `/etc/init.d/noip2 restart` calls and the
  register flow's `/etc/init.d/frpc restart` to two new
  sudoers-registered root helpers (`web888-duc`, `web888-frpc`;
  two-phase systemd-run apply like `web888-wificonfig`), and the DUC
  form now also sends its Host field (`-H`), which stock dropped on
  the floor. KNOWN-ISSUES §3 rewritten accordingly.
- **`web888-duc`** validates credentials with a real No-IP `nic/update`
  probe — helper exit code = the form's status map (0 ok / 100 bad
  credentials / 102 no host / 103 host not on account; stock's 300 is a
  websdr-internal pclose code a child cannot produce, exit codes wrap
  at 255, so helper-side failures surface as "DUC internal error: 1"
  with the reason in the websdr log) — then renders
  `/etc/default/noip-duc` (the packaged unit's EnvironmentFile, `NOIP_*`
  variables, 0600); the `start` verb enables+restarts
  `noip-duc.service`. Public-IP discovery is server-side (No-IP
  dns/http) — correct behind NAT, where the stock `-I eth0` reported an
  RFC1918 address. The form's Host field is what gets updated; stock
  never passed it to noip2, and noip-duc requires an explicit hostname.
- **`web888-frpc`** validates the admin-rendered
  `/var/lib/web888/config/frpc.toml` (schema sanity + `frpc verify`),
  installs it as `/etc/frp/frpc.toml` (0600 — the path the packaged
  frpc.service runs with, and the file manual frpc users edit) and
  enables+restarts `frpc.service`.
- `scripts/test-duc-frpc-helpers.sh` — host-side unit tests for both
  helpers (mocked curl/systemctl/frpc): the exit-code contract, quoting
  round-trips through the EnvironmentFile, staged-file re-validation,
  and "failed probes leave nothing behind".

### Changed

- `noip-duc.service` / `frpc.service` become enabled only after the
  first successful configure from the admin console (stock parity:
  `frpc`/`noip2` sat in the stock default runlevel). Until then they
  stay disabled exactly as before — the build-time disable and
  `80-web888.preset` are untouched, so the step-3.5 QEMU gate is
  unaffected.

### Fixed

- **web888-websdr.service**: dropped the ExecStopPost frpc-stop hook —
  it tested `/etc/web888/frpc.toml`, a path nothing ever wrote, so it
  never ran. Making it live would have been a regression: `frpc stop`
  exits cleanly, which `Restart=on-failure` does not revive, so every
  websdr restart would permanently drop the reverse-proxy tunnel.

### Verified

- `scripts/test-duc-frpc-helpers.sh`: 33/33 on the host (mocked).
- The rendered frpc template passes real `frpc verify` (frp 0.71.0).
- `web888-websdr_2026.730-11_armhf.deb` built in the armhf chroot; deb
  content sentinels passed (both helpers 0755 under
  /usr/lib/web888/root-helpers/, sudoers 0440 with all five helpers,
  unit without the dead ExecStopPost).
- Rootfs install + step-3.5 checks: seed-defaults intact, `visudo -c`
  clean, `/etc/systemd/system-preset/80-web888.preset` in place,
  `noip-duc.service`/`frpc.service` disabled pre-configure,
  `/etc/default/noip-duc` absent.
- QEMU boot gate: `build-image.sh uboot` + `test-qemu.sh uboot` reached
  the serial login prompt with local-fs.target healthy; the only failed
  unit is networking.service (documented QEMU cadence-GEM PHY
  limitation, same as the 2026-08-18 reference log). The step-3.5
  additions to `qemu-verify-step35.sh` (helper presence/perms, sudoers
  callability, disabled pre-configure) run in CI's final-image pass.
- On-device live verification (real No-IP credentials / frps round
  trip): pending — tracked in `docs/dev/TODO.md`.

### Build-infra fixes hit along the way

- `install-websdr.sh` / `install-debs-apt.sh`: `--force-confnew` for the
  image-build rootfs (a persistent work/rootfs from an older run must
  take the packaged conffiles — e.g. the sudoers drop-in — instead of
  dying on a conffile prompt under non-interactive stdin). On-device
  apt upgrades keep dpkg's default keep-local policy, unchanged.

## [2026-08-24] — websdr: USB-WiFi AP mode live-verified on MT7612U; two wificonfig fixes

### Fixed

- **`web888-wificonfig`: AP→AP reconfiguration never took effect.** The
  apply path used `systemctl enable --now hostapd/dnsmasq`, which is a no-op
  while the units are already running — changing SSID/password in the admin
  UI rewrote `/etc/hostapd/hostapd.conf` on disk but the running daemon kept
  its stale in-memory config until reboot. Now `systemctl enable` +
  `systemctl restart` (restart starts when stopped, reloads when up).
- **`web888-wificonfig`: mode switches left residue behind.** `ifdown wlan0`
  ran *after* overwriting the interfaces.d drop-in, so it executed against
  the new definition and could not release the old mode's state — switching
  AP→client left the static 192.168.42.1/24 on wlan0 (and vice versa for
  daemon pidfiles). Both branches now tear down under the previous
  definition first (the rule the `off` branch already documented), then
  install, then `ip addr flush dev wlan0` as belt-and-braces before ifup.

### Verified

- Full hardware E2E of the existing console WiFi feature with an **MT7612U**
  dongle (`0e8d:7612`, mt76x2u, AP-capable per `iw list`) and a real client:
  hotspot button (`ap-defaults` → SSID `web-888`), staged custom SSID via the
  Network-tab path (`ap` verb), WPA2-PSK association (`wpa_state=COMPLETED`,
  RSN pairwise handshake on the hostapd side), dnsmasq DHCP
  (DISCOVER→OFFER→REQUEST→ACK, lease recorded), and L3 connectivity
  (3/3 ping to 192.168.42.1). AP↔client round trip leaves no address or
  service residue; device restored to client-on-DLINK steady state.

## [2026-08-24] — rootfs: complete USB WiFi firmware coverage

### Added

- **Full USB-WiFi firmware set** in `configure-rootfs.sh` step 6: added
  `firmware-carl9170`, `firmware-libertas`, `firmware-ti-connectivity`,
  `firmware-zd1211` alongside the existing six packages so that every USB
  WiFi adapter class the 6.12 kernel supports works out of the box
  (carl9170 was already named as a supported chipset in the comment, but
  its firmware package was never actually installed). x86/server-only
  firmware (iwlwifi, intel/amd/nvidia graphics, qlogic/bnx2/netxen, …)
  stays deliberately excluded — dead weight on armhf.

### Fixed

- **Dev unit shipped a stale firmware set**: its image predates the
  `firmware-atheros` / `firmware-mediatek` additions, so an MT7612U dongle
  (`0e8d:7612`) failed probe with `-ENOENT` on `mt7662_rom_patch.bin` and
  no `wlan0` ever appeared. Installed live over SSH
  (`firmware-mediatek` + the four new packages): `modprobe -r mt76x2u &&
  modprobe mt76x2u` re-probed cleanly (ROM patch + firmware loaded,
  Firmware Version 0.0.00) → `wlan0` up immediately, no reboot needed.
  Fresh images now carry the complete set from step 6 automatically;
  live-sync of already-flashed units is folded into the next reflash gate
  (TODO fresh-image hardware verification).

## [2026-08-23] — rootfs: suppress ARP flux between eth0 and wlan0

### Fixed

- **WiFi unreachable whenever the ethernet cable was pulled** (reproduced on
  the stock firmware too): with eth0 + USB wlan0 sharing one bridged L2,
  kernel ARP defaults (`arp_ignore=0` / `arp_announce=0`) made the board
  answer ARP for *any* local address on *every* interface, so clients bound
  the wlan0 IPv4 to **eth0's MAC**; pulling the cable then blackholed the
  WiFi path instantly (replugging revived it). Secondary fallout of the same
  flux: dhcpcd's RFC 5227 defence saw the other interface's replies as
  hostile claims and delete/re-DHCP-looped the eth0 lease every ~15 s, and
  avahi kept renaming `web888` → `web888-N` chasing the phantom conflicts.
  Root cause captured live on hardware (tcpdump dual-reply evidence +
  client neigh-table poisoning reproduced twice); fix verified on hardware:
  correct MAC learned immediately after setting `arp_ignore=1` /
  `arp_announce=2`, 30/30 packets with zero loss while unplugged, claim loop
  silent. Shipped as the `70-web888-arp-flux.conf` sysctl drop-in in
  `configure-rootfs.sh` (all/default/lo pairs; kernel combines per-interface
  values as max(all, dev) so hotplug USB wifi is covered); the dev unit runs
  the same values hand-applied until its next reflash (verification folded
  into the TODO fresh-image hardware gate).

## [2026-08-20] — docs: correct USB connector facts — no USB-A on board, two Type-C ports, adapter power-draw matters

Earlier docs (including the 2026-08-19 entry below) framed the
Web-888 as having a marginal direct USB-A plug, and recommended a
Type-C→Type-A adapter as a workaround for power-hungry dongles. The
premise was wrong: **the board has no USB Type-A socket at all** —
it has two USB Type-C receptacles, of which one is the USB data
port (driven by the usual `e0002000` / ULPI / SMSC USB3320 stack)
and the other is **power-only**. USB-A peripherals therefore always
require a Type-C→Type-A adapter on the data Type-C; the question
then becomes which adapter itself enumerates the peripheral.
Live-verified 2026-08-20 on the dev unit, same RTL8188EUS dongle
(0bda:8179) on the same data Type-C port: **one** Type-C→Type-A
adapter lets it enumerate as high-speed (`rtl8xxxu` binds,
`wlan0` active-scans APs), and a **different, higher-power-draw**
adapter prevents enumeration (EHCI `PORTSC` sweep over the 1-second
window, `CCS` stays 0, no `new XX-speed USB device` line). The
hardware is fine; **adapter choice is the discriminating variable**.

### Fixed

- **`docs/research/hardware-facts.md`** — USB host port bullet
  rewritten: board has no USB-A socket; one of the two Type-C
  ports is the USB data port, the other is power-only; USB-A
  peripherals must use a Type-C→Type-A adapter on the data Type-C,
  and adapter power draw matters. The 2026-08-19 "live-verified"
  sub-bullet replaced with the 2026-08-20 adapter-vs-adapter test.
- **`docs/research/hardware-reference.md`** — physical connector
  diagram corrected: `[USB HOST] (USB-A)` → `[USB-C DATA] (Type-C)`;
  bullet rewritten to spell out the data Type-C vs the power-only
  Type-C and the adapter caveat.
- **`docs/user/troubleshooting.md`** §10 — WiFi troubleshooting
  now opens with "the board has no USB-A socket; the only USB data
  connector is one of the two Type-C ports" and tells the user to
  swap adapters, not to keep retrying the same one.
- **`docs/user/quick-reference.md`** — `WiFi (USB dongle)` section
  gains a `USB connector note` block summarising the same caveat.
- **`docs/dev/KNOWN-ISSUES.md`** §8 — entire section rewritten in
  the corrected framing; the 2026-08-19 "USB-A plug is marginal /
  contact integrity on the A-plug" diagnosis collapsed (it was
  based on a non-existent connector), and the live evidence
  reframed as an adapter-vs-adapter power-draw test.
- **`README.md` / `README.zh-CN.md`** — Highlights bullet: USB-A
  caveat → "the board has no USB Type-A port; one of the two
  Type-C ports is data, the other is power-only; USB-A peripherals
  need a Type-C→Type-A adapter, and adapter power draw matters".

### Notes

- The 2026-08-19 `kernel/usb: validate USB-WiFi stack on the 6.12
  kernel (software ready; board VBUS caps RTL8188EUS)` entry and the
  same-day `docs: USB-A WiFi dongle recovery resolved via
  Type-C→Type-A adapter` entry are NOT rolled back — the
  underlying evidence (host controller / PHY / driver-stack health,
  the failure-mode traces, and the working-adapter enumeration) is
  all still true; only the identifying hypothesis ("the USB-A plug
  on the board is the marginal element") is wrong, because the
  board has no USB-A plug. The good adapter from the 2026-08-19
  test still enumerates the dongle today.
- Earlier versions of the affected docs (hardware-facts.md,
  hardware-reference.md, troubleshooting.md, quick-reference.md,
  KNOWN-ISSUES.md §8, README.md, README.zh-CN.md) are reachable
  via `git log` / `git checkout` for archaeology if anyone needs to
  cite the mistaken framing directly.

## [2026-08-20] — websdr: admin-page WiFi (Client STA + AP) adapted for Debian

The stock admin Network-tab "USB WIFI Dongle Mode" switch (AP/Client)
and the Console-tab "enable hotspot" button now actually configure WiFi
on the Debian image instead of printing "not present on Debian".
Live-verified on hardware (192.168.27.5, RTL8188EUS client-mode dongle).

### Added

- **`web888-wificonfig` root helper** (`packaging/web888-websdr/debian/
  root-helpers/`) — clones the `web888-netconfig` sudo-helper pattern.
  Verbs: `client` (wpa_supplicant.conf + interfaces.d/wlan0, ifup wlan0),
  `ap` (hostapd.conf + dnsmasq drop-in 192.168.42.20-254 on
  wlan0=192.168.42.1/24), `ap-defaults` (stock hotspot semantics:
  web-888/88888888), `off` (remove all WiFi config). The helper owns all
  config templates; websdr only stages an SSID=/PASSWORD= file in
  `/var/lib/web888/wificonfig/` — the helper validates (printable ASCII,
  no quotes/backslashes, SSID 1-32, password 8-63 or empty) and renders
  everything itself. Sandboxed execution: validation/render happens
  inside the websdr sandbox, the system-mutating phase runs via
  `systemd-run --wait --pipe --collect` transient unit (same escape as
  `web888-poweroff`). Idempotent: a content key over the rendered tree
  (`/var/lib/web888/wificonfig/applied.key`) makes restarts/crashes
  no-ops instead of re-bouncing wlan0. AP mode probes `iw list` for the
  AP interface mode at runtime and refuses with a clear message on
  incapable dongles (e.g. the RTL8188EUS/rtl8xxxu shipped with many
  units has managed+monitor only).
- **Patch 0023** (`config/websdr/patches/0023-wifi-config-debian.patch`)
  — `rx_init.cpp`: new `adm.wifi_configured` bool (default false) gating
  a start-time hook that, only when the user has actually configured
  WiFi, stages the credentials and runs
  `sudo -n .../web888-wificonfig client|ap`; `admin.js`: the three
  Network-tab WiFi widgets get wrapper callbacks that set
  `wifi_configured` on real user edits (stock defaults alone never
  trigger a reconfigure — a fresh image does not touch the network),
  and the Console-tab "enable hotspot" button now calls
  `web888-wificonfig ap-defaults`.
- **`scripts/configure-rootfs.sh`** — installs `dnsmasq`,
  `firmware-atheros`, `firmware-mediatek` (matching the kernel's
  ATH9K_HTC/CARL9170/MT7601U=m drivers so AP-capable dongles work);
  `dnsmasq.service` added to the 80-web888.preset disable list so it
  only runs under `web888-wificonfig ap`.

### Fixed (hardware bring-up, same-day)

Four bugs found and fixed during on-device verification of the above:

- **Apply unit killed its own daemons** — ifup spawns wpa_supplicant /
  dhcpcd as children of the transient apply unit; the default
  `KillMode=control-group` SIGTERMed the whole cgroup when the unit's
  main process exited, so WiFi died seconds after a successful apply.
  The unit now runs with `KillMode=process` (verified on-device that
  `--wait` still returns immediately and the daemons survive unit
  deactivation).
- **`RemainAfterExit=yes` hung every caller** — the first attempt at the
  above used a lingering oneshot unit; `systemd-run --wait` then blocked
  until the unit became inactive, i.e. forever (websdr boot hook blocked
  ~80 s, CLI calls hung indefinitely). Reverted in favour of
  `KillMode=process`.
- **Transient-unit name poisoning** — `systemd-run` refuses to start a
  unit whose name is still loaded, and the RemainAfterExit-era unit
  never unloaded. Unit name is now unique per run
  (`web888-wificonfig-apply-$$`); teardown of a previous apply's daemons
  relies on phase 2's `ifdown` (pidfile-based, works across cgroups).
- **`off` left wpa_supplicant/dhcpcd orphaned** — phase 1 deleted the
  interfaces.d drop-in before phase 2 ran `ifdown wlan0`, so ifdown had
  no iface definition to tear down and the daemons survived. Removal now
  happens entirely in phase 2, ordered ifdown → delete → flush.

### Notes

- Application timing: the widgets carry `w3-restart`, so the admin page
  restarts websdr after an edit and the hook applies WiFi at start —
  same model as other restart-class admin settings.
- No UI "Off" option (stock widget is a two-state AP/Client switch);
  to stop WiFi management: `sudo /usr/lib/web888/root-helpers/web888-wificonfig off`
  and set `wifi_configured` false in `/var/lib/web888/config/admin.json`
  (see `docs/user/usage.md`). NAT/forwarding for AP clients is out of
  scope.
- `debian/changelog`: `2026.730-10` (UNRELEASED).

## [2026-08-19] — docs: USB-A WiFi dongle recovery resolved via Type-C→Type-A adapter

### Fixed
- **Board USB-A port reliably enumerating an RTL8188EUS dongle**
  (`docs/dev/KNOWN-ISSUES.md` §8) — the earlier diagnosis ("USB-A VBUS
  cannot sustain the ~500 mA inrush → needs a self-powered hub") was
  **superseded**: connecting the same dongle through a **Type-C→Type-A
  adapter** makes it enumerate and work with zero code/DT change. A
  passive adapter adds no power, so the real constraint was marginal
  **contact / signal integrity on the direct USB-A plug**, not VBUS
  current. Live-verified 2026-08-19: dongle enumerates as `0bda:8179`
  high-speed, `rtl8xxxu` loads `rtlwifi/rtl8188eufw.bin`, `wlan0` comes
  up, active scan finds APs. KNOWN-ISSUES §8 rewritten to a resolved
  note + user-facing adapter suggestion; the `self-powered hub` advice
  is retained as an optional belt-and-braces workaround. TODO's
  "powered-hub USB-WiFi rerun" under the fresh-image hardware gate is
  dropped (the discriminating test is done — it was the adapter, not a
  hub).
- **`docs/research/hardware-facts.md`** — appended the live-verified
  adapter finding to the USB host port bullet.

## [2026-08-19] — docs: post-refactor cleanup (TODO/KNOWN-ISSUES prune, stale boot-flow fixes)

Documentation-only sweep: remove completed/resolved items that had
accumulated behind the August build-out, and fix docs still describing
pre-ext4-/boot or pre-APT-repo flows. No code changed.

### Removed

- **KNOWN-ISSUES §6 (/admin websocket frame corruption)** — FIXED by 0151
  (+ the 0152 regression fix), deployed 2026-08-14 and hardware-verified
  (frame validator 4 × 60 s clean, dual-tab admin soak, 7/7 extension
  reloads). Per the file's policy resolved items are removed once
  verified; history lives in the 2026-08-13/14 entries and
  `mongoose-websocket-frame-corruption-investigation.md`. Also removed
  the §4 0148 watchlist bullet — its watch condition ("real connection
  errors still closing/logging correctly") was covered by those soaks
  (zero console errors, zero `mg_error`).
- **TODO.md completed items**: the step-6 hardware-gate checkboxes
  (incl. "Kernel-update SOP final docs sync (P3)" — done in this sweep),
  the web888-boot deb entry (repo live 2026-08-16, fresh-flash hardware
  boot 2026-08-18, docs close-out done here), Red Pitaya step 4 (docs
  already in post-execution state: coexistence doc §6 resolved, port
  guide marked implemented), the ext4 /boot refactor section (landed
  2026-08-18, QEMU-validated by the CI gates), and the FSBL F1 historical
  feasibility narrative (kept as a short done entry + the one open
  optional-provenance sub-item). All still-owed hardware checks are
  consolidated into a single **"Fresh-image hardware validation"** item
  (KNOWN-ISSUES §7 reflash verify, ext4-/boot hardware boot, fresh-image
  reboot-loop/E2E, 0153 log check, §8 powered-hub rerun). Distribution
  section updated: repo/images are live; only the `web888-repo` keyring
  deb remains open. The "Completed feature set" gains web888-boot and
  CI-distribution bullets and drops stale descriptions (initramfs, FAT
  kernel, "46 cherry-picks").

### Fixed (stale docs)

- **`docs/dev/kernel-update-sop.md`** — rewritten for the current chain:
  kernel boots from the rootfs `/boot/zImage` symlink (hook-managed),
  FAT firmware at `/boot/firmware` untouched by kernel updates, QEMU
  gate is `test-qemu.sh uboot` (the phy@7 dtb-swap procedure was the old
  direct-kernel gate), shipping is apt/CI-first with dpkg field-update
  fallback, rollback via the `/boot/zImage.prev` symlink. The old text
  still described the FAT-kernel + `build-bootbin.sh uboot`-per-update
  flow.
- **`README.md` / `README.zh-CN.md`** — "kernel/dtb load from the FAT
  partition" → boot.scr/uEnv/dtb on FAT + kernel ext4-loaded from rootfs;
  dropped "busybox initramfs switch_root" from the current-chain bullets
  (stub rollback chain only); stale cherry-pick count → "through 0153";
  added the USB-A VBUS caveat (KNOWN-ISSUES §8) to the WiFi-dongle
  highlight.
- **`docs/research/hardware-facts.md` "DT deploy lesson"** — still
  described the stub chain (dtb embedded in boot.bin, `/boot/firmware/
  web888.dtb` "not used by the boot flow"); in the U-Boot chain
  boot.scr loads the dtb from FAT and it ships/updates via the
  web888-boot deb (postinst, `d00dfeed`-guarded). The 2026-08-18 path
  sweep had only fixed the mount path, not the substance.
- **`docs/user/flashing.md` §5, `usage.md`, `troubleshooting.md` §9** —
  the scp + `dpkg -i` update flow replaced by the preconfigured APT
  repo (`apt update && apt upgrade`; manual flow kept as fallback for
  older images); stale `test-qemu.sh final` → `uboot` (flashing,
  troubleshooting, quick-reference); troubleshooting §3.5 DT deploy and
  flashing §5 DT bullet rewritten to the FAT-dtb/web888-boot-deb flow.
- **`docs/user/building.md`** — documented the `DEB_SOURCE=apt|local`
  knob (apt is the default; no local deb builds) and relabeled the
  manual per-step listing as the `local` path, adding the missing
  9b/9c web888-boot deb steps.
- **`docs/dev/github-ci-apt-repo.md` §8** — dropped the two completed
  open items (pre-publish QEMU smoke gate, image build workflow);
  **`github-ci-apt-repo-research.md`** status header no longer says
  "Part 2 remains research only" (live since 2026-08-17); `docs/dev/
  README.md` index description matched up.

## [2026-08-19] — kernel/usb: validate USB-WiFi stack on the 6.12 kernel (software ready; board VBUS caps RTL8188EUS)

### Verified
- **WiFi stack is end-to-end present on every image** (no code change):
  - `rtl8xxxu.ko` (RTL8188EU/EUS included in the supported chipset list)
    is built into `6.12.100-web888` and loads cleanly with `modprobe
    rtl8xxxu` (net deps `cfg80211` + `mac80211` resolve).
  - Firmware `rtl8188eufw.bin` is shipped via `firmware-realtek` and
    installed at `/lib/firmware/rtlwifi/`.
  - `wpasupplicant`, `hostapd`, `iw`, `wireless-tools`, `rfkill`,
    `wireless-regdb` are installed by `scripts/configure-rootfs.sh:143`.
  - `usbwatch-style` debugging (the new `scripts/hw-test/` slot is
    unchanged — the on-device probes below were driven by hand from the
    console).
- **Host controller is healthy**: hot `unbind` + `bind` of `chipidea-usb2`
  re-establishes the SMSC USB3320 ULPI PHY (`ULPI integrity check:
  passed`), EHCI starts cleanly; `0bda:8179` U 盘 enumerates as a
  high-speed device with full descriptor dump; `iw dev` on the booted
  image lists no interfaces (no WiFi present by default).

### Discovered
- **Board USB-A port VBUS cannot sustain RTL8188EUS-class WiFi dongles**
  (`docs/dev/KNOWN-ISSUES.md` §8). A live HUD of the evidence (PORTSC
  register, dmesg tail, `lsusb`) is captured in this probe; the smoking
  gun is a 1-second PORTSC state change (0x8c501c00 → 0x8c501000) with
  CCS=0 throughout and zero `new XX-speed USB device` lines printed
  during the brief connect window — the dongle's pull-up is asserted
  for less than the HUB debounce time (100 ms). The Fanxiang U 盘
  enumerates at the same port because it draws under ~100 mA from
  inrush through sustained load; the 8188EU needs a ~500 mA inrush at
  plug-in. **No code change can fix this** — discriminating test
  (powered hub) is queued in `TODO.md`.
- **`ulpi-phy` driver has a NULL-deref in `ulpi_phy_remove`** that
  fires on manual `unbind` of the PHY (`echo e0002000.phy0 >
  /sys/bus/platform/drivers/ulpi-phy/unbind` while `chipidea-usb2` is
  also unbound). Triggered live during the probe — the OOPS killed the
  invoking shell but didn't crash the system; the wedged driver state
  delayed the subsequent `reboot` recovery by ~10 minutes (normal
  boot is 29 s). The same path is unreachable through normal operation
  (no kernel-internal caller unbindles the PHY), so this is a
  known-bad-only path. Documented in `KNOWN-ISSUES.md` §4 (watchlist).

### Notes
- The probe also confirmed the upstream-web `configure-rootfs.sh` change
  was sufficient: `lsusb` was available on the device without an extra
  `apt install` (the today's `usbutils` install landed first, helpful
  for the read-only `lsusb` outputs above).

## [2026-08-19] — rootfs: install usbutils by default (provides lsusb)

### Added
- **`usbutils` shipped on every image** (`scripts/configure-rootfs.sh`):
  added to the admin-console tooling apt-get block so USB peripherals can
  be diagnosed out of the box. Most useful when a WiFi dongle's chipset
  is not recognised by any of the firmware packages installed above —
  `lsusb -v` and `lsusb -t` identify the VID/PID and bus topology before
  a manual `modprobe`. Install-only; no configuration written.

## [2026-08-19] — ci: fix upstream-watch workflow_call permission validation

### Fixed
- **`upstream-watch.yml` was rejected by GitHub's workflow validation**
  ("requesting 'actions: write', but is only allowed 'actions: none'"): the
  three `workflow_call` caller jobs (rebuild / websdr-rebuild /
  redpitaya-rebuild) invoke publisher workflows that declare `contents:
  write` + `actions: write` (their publish jobs fire `repository_dispatch`),
  but the caller only granted `contents: write` at workflow level. Unlisted
  scopes default to `none`, and under `workflow_call` permissions can only be
  downgraded (never elevated) downstream, so GitHub statically rejected the
  file. Each caller job now carries a matching job-level `permissions:
  {contents: write, actions: write}` (the documented per-`uses`-job pattern),
  keeping the `check` job at `actions: none`.

## [2026-08-18] — image build: rename first-boot preset to 80-web888.preset (networkd fix, take 2)

### Fixed
- **Preset ordering made the networkd disable a no-op**
  (`scripts/configure-rootfs.sh`): the first-boot preset policy shipped
  earlier today as `/etc/systemd/system-preset/99-web888.preset` on the
  assumption that a lexicographically later file overrides
  `90-systemd.preset`. systemd applies preset files in lexicographic order
  and the FIRST matching line wins (systemd.preset(5)), so
  `90-systemd.preset`'s `enable systemd-networkd.service` /
  `enable systemd-networkd-wait-online.service` lines beat the 99- file and
  a fresh flash still booted with networkd enabled (wait-online stalled ~2
  min then failed; confirmed on hardware — the enablement symlinks carry the
  systemd deb's build-date mtime, minted by the first-boot preset pass while
  the clock sits at TIME_EPOCH). Renamed to `80-web888.preset` so the
  disable lines match first; verified with a `systemctl --root` scratch
  experiment (90-enable + 99-disable → unit enabled; 90-enable + 80-disable
  → not enabled). The in-chroot `systemctl disable` calls stay as a guard
  but were always a no-op — the networkd symlinks are minted by the
  first-boot preset pass on device, never during the build.
- **QEMU regression check now asserts** (`scripts/qemu-verify-step35.sh`):
  the "unwanted units disabled" check only printed `is-enabled` states
  (`|| true`), so the ordering bug above passed the gate; the check now
  fails when any of the five units (chronyd-restricted, noip-duc, frpc,
  systemd-networkd, systemd-networkd-wait-online) reports `enabled`.

## [2026-08-18] — ci: heal /boot/zImage repo skew, dedup build-image triggers

### Fixed
- **CI bootstrap deadlock** (`scripts/install-debs-apt.sh`): the ext4 /boot
  refactor made the apt-mode installer verify the `/boot/zImage` symlink,
  but the published APT repo still carried pre-hook `web888-boot
  2026.07-2+ci17` (whose chroot hook was a deliberate no-op). The
  build-boot-deb smoke gate builds its baseline from the PUBLISHED repo, so
  it could never pass with the old deb — and the fixed deb could never be
  published. build-boot-deb #18 and build-image #17/#18 all failed with
  `FATAL: /boot/zImage symlink missing`. The installer now heals the link
  (runs the shipped hook if present, else creates it directly) with a loud
  WARNING before verifying — a heal needed with a current repo deb still
  signals a hook regression in the log.
- **Heal fallthrough for no-op hooks** (`scripts/install-debs-apt.sh`): the
  first heal version trusted a present hook to create the link, but ci17's
  hook is a deliberate chroot no-op (guards on `/boot/boot.bin`, absent in
  the image-build chroot), so the heal printed its WARNING and the verify
  still FATALed (build-image red again after the deb builds went green).
  The heal now falls through to a direct `ln -sfn` whenever the link is
  still missing after the hook attempt. Reproduced and verified in a
  minimal local chroot against three fixtures: ci17-style no-op hook,
  hook absent, and a working ci18-style hook.
- **Smoke gate strictness** (`scripts/ci/qemu-smoke-deb.sh`): the
  web888-boot recipe now force-recreates `/boot/zImage` via the deb's own
  `zz-web888-zimage` hook after deleting it, so a broken hook in the deb
  under test cannot hide behind the installer heal.

### Changed
- **build-image trigger logic** (`.github/workflows/build-image.yml`): a
  push-triggered run now checks whether the push also matches any deb-publishing
  workflow's paths (union mirrored in `scripts/ci/deb-trigger-paths.txt`, matched
  by `scripts/ci/matches-deb-triggers.sh`); if so the image build is skipped
  and the deb publishers' `debs-published` dispatch runs it instead, against
  debs that actually include the push. Previously the push-triggered run built
  against the PRE-push repo and raced the dispatch-triggered run (observed:
  #17 push + #18 dispatch for the same sha, both red because the repo deb
  predated the scripts). Dispatch and manual runs are unaffected;
  `workflow_dispatch` is the recovery path when a deb workflow self-skips on
  an unchanged inputs hash. Concurrency now also cancels in-progress runs.
  The paths union is manually mirrored — a comment above each deb workflow's
  `paths:` block warns to keep them in sync.

## [2026-08-18] — websdr: backfill manifest/PROVENANCE docs for patches 0151/0152

### Fixed
- `config/websdr/cherry-picks.manifest` was missing the `applied` lines for
  0151 (websocket sends via the s2c queue) and 0152 (control messages survive
  s2c queue overflow), and `cherry-picks/PROVENANCE.md` was missing the 0152
  section (0151's section existed). Documentation-only gap — both patches
  were always built and applied, since `debian-patches-series` (copied to
  `debian/patches/series` at build time) is the authoritative apply list, not
  the manifest. Backfilled both manifest lines with the upstream-status
  column (`none (Web-888 local fix)`) and full root-cause descriptions, plus
  a complete PROVENANCE entry for 0152.

## [2026-08-18] — websdr: silence the admin status-tab 1 Hz "unknown command" spam

### Fixed
- New patch `config/websdr/cherry-picks/0153-admin-status-poll-unknown-cmd-noise.patch`:
  0145's admin.js resync to KiwiSDR v1.902 added a 1-second `status_focus()`
  poll sending `SET xfer_stats` and `ADM antsw_GetCurrentAnt`; RaspSDR's
  server implements neither, so it logged `ADMIN: unknown command` twice per
  second while an admin status tab was open. Both sends removed — nothing
  ever rendered from their replies (no server responses; the ant_switch
  extension JS never loads on the Web-888 admin page). Verified: full
  54-patch series applies with `-F 0`, `node --check` clean. Runtime
  hardware confirmation (absence of the log lines) still owed.

## [2026-08-18] — ext4 /boot: kernel boots from rootfs, FAT becomes /boot/firmware

### Changed
- `config/u-boot/boot.cmd`: the kernel is now ext4-loaded from the rootfs
  partition (`/boot/zImage` symlink, fallback `/boot/zImage.prev`); dtb,
  boot.scr and uEnv.txt stay on FAT p1, which mounts at `/boot/firmware`.
- `zz-web888-zimage` hook: manages the `/boot/zImage` + `/boot/zImage.prev`
  symlinks instead of copying the kernel onto FAT — no copy seam, no brick
  guard needed, and the hook now runs correctly inside the build chroot.
- `web888-boot` postinst: payload installs to `/boot/firmware`; old-layout
  devices fail the guards and no-op safely; a kernel-hook fallback covers
  the chroot install order. web888-boot deb bumped to 2026.07-3.
- `build-image.sh` / `install-debs-apt.sh` / `test-qemu.sh`: uboot mode no
  longer reads `output/zImage`; the image build asserts the rootfs
  `/boot/zImage` symlink exists (kernel hook ran in the chroot).
- fstab: FAT p1 mounts at `/boot/firmware`; kernels live in the rootfs
  `/boot`. web888-growroot is untouched.
- FAT partition shrunk 128→64 MiB (firmware-only payload ≈3 MB, >10×
  headroom); start offset stays 1 MiB, FAT32 unchanged; the reclaimed space
  goes to the rootfs. web888-growroot needs no change (partition-number
  based).
- docs: `building.md` partition description updated for the new layout (and
  fixed: the image is MBR, not GPT); `AGENTS.md` boot-chain summary updated.
- Docs sweep follow-up: hardware-facts.md DT-deploy lesson, TODO.md web888-boot deb entry, github-ci-apt-repo.md §8, and install-boot-deb.sh comment updated to the /boot/firmware layout.

## [2026-08-18] — web888-websdr: drop broken vendored dumphfdl, use system package

### Fixed

- **The vendored dumphfdl shipped at `/usr/lib/web888/dumphfdl` cannot run**:
  built from the websdr `externals/dumphfdl` submodule, its library linkage
  does not match the Debian trixie runtime. The system `dumphfdl` package
  (already a hard `Depends` of web888-websdr since -9) installs a working
  binary at `/usr/bin/dumphfdl`.
  - Patch 0006 renamed to `0006-hfdl-system-dumphfdl.patch` and now execs
    `/usr/bin/dumphfdl` instead of `DIR_LIBEXEC "/dumphfdl"`.
  - The vendored binary is no longer installed (`debian/install`); the
    submodule is still compiled because `ENABLE_HDFL` also gates the HFDL
    extension itself, so it cannot simply be switched off.

## [2026-08-18] — image build: keep chronyd-restricted / noip-duc / frpc / networkd off (first-boot preset fix)

### Fixed

- **Four systemd units misbehaved on every fresh-flash boot** (found on
  hardware 2026-08-18):
  - `chronyd-restricted.service` — chrony 4.6 ships this unit with
    `Conflicts=chronyd.service` (alias of `chrony.service`); both were enabled
    → boot race. When restricted wins (observed on this boot), `chrony.service`
    never runs and NTP is completely dead. The restricted unit itself fails
    with `shmget() failed: Permission denied` because the image's chrony.conf
    uses SHM/PPS refclocks, which the sandboxed restricted unit cannot use.
  - `noip-duc.service` — pulled in by the web888-websdr `Depends`; postinst
    self-enables, but the package is unconfigured (no
    `/etc/default/noip-duc`) → guaranteed start failure.
  - `frpc.service` — same story (web888-websdr `Depends`, no frpc.ini): it
    crash-loops on `RestartSec=5s`, so it shows as `activating` rather than
    in `systemctl --failed`.
  - `systemd-networkd-wait-online.service` — Debian's `90-systemd.preset`
    enables networkd, but the image network stack is ifupdown + dhcpcd;
    networkd manages no links → wait-online blocks ~2 min at every boot and
    then fails.
- Root cause of "why did chronyd-restricted suddenly start this time": the
  image ships an **empty `/etc/machine-id`**, so the first boot on device runs
  systemd's first-boot preset pass (machine-id(5) "First Boot Semantics":
  PID 1 presets units, default policy = enable). It force-enabled every unit
  with an `[Install]` section — including chronyd-restricted — even though
  only `chrony.service` was enabled in the image at build time. Device
  evidence: the force-enabled units' symlinks carry the first-boot epoch
  timestamp (2026-04-14 03:38:09, the systemd build date the clock starts
  from) while chrony.service's symlink carries the CI build time. The
  chrony-vs-restricted race had been present on every flash; earlier boots
  just happened to be won by chrony.
- Fix, all in the image build (device untouched):
  `scripts/configure-rootfs.sh` disables chronyd-restricted and
  systemd-networkd{,-wait-online} in-chroot AND writes
  `/etc/systemd/system-preset/99-web888.preset` (sorts after
  `90-systemd.preset`, overriding its networkd enables) disabling
  chronyd-restricted, noip-duc, frpc, systemd-networkd and
  systemd-networkd-wait-online so the first-boot preset pass keeps them off;
  `scripts/install-debs-apt.sh` and `scripts/install-websdr.sh` (both
  DEB_SOURCE paths) disable noip-duc + frpc after the websdr install. QEMU
  regression check added to `scripts/qemu-verify-step35.sh` (the five units
  must report `disabled`, chrony.service `enabled` — QEMU runs the same
  first-boot preset pass as hardware). Pending: image rebuild + reflash.
- noip-duc and frpc stay installed but disabled: the WebSDR admin DDNS /
  reverse-proxy UIs expect the binaries; users who configure them can
  `systemctl enable --now noip-duc` / `frpc`.

## [2026-08-18] — web888-boot: kernel hook keeps FAT zImage in sync with kernel debs

### Fixed

- Kernel deb installs/upgrades never updated the FAT `zImage` that U-Boot
  actually boots: `/etc/kernel/postinst.d/` was empty, `boot.cmd` loads the
  fixed name `zImage` from p1, and the only sync point was the build-time
  copy in `install-debs-apt.sh`. A `linux-image-*-web888` upgrade on a live
  system left the board booting the old kernel.

### Added

- `packaging/web888-boot/zz-web888-zimage`, shipped as
  `/etc/kernel/postinst.d/zz-web888-zimage` in the web888-boot deb. The
  kernel-deb postinst (`run-parts` over `/etc/kernel/postinst.d`) calls it
  on every kernel install/upgrade; it copies `/boot/vmlinuz-<kver>` to
  `/boot/zImage` via temp-file + sync + rename, rotates the old image to
  `zImage.prev` (U-Boot's existing fallback), refuses non-gzip images so a
  bad kernel package cannot brick boot, and no-ops outside the live system
  (chroot / non-vfat `/boot` / missing `boot.bin`). Integrated into
  `scripts/build-boot-deb.sh` staging and sentinel verification.

### Fixed

- **`build-kernel-deb.yml` / `build-boot-deb.yml`** — the new smoke jobs
  failed their first CI run at `env-setup.sh` (`MISSING bsdtar`): the
  hand-copied apt list had drifted from `build-image.yml`'s (missing
  `libarchive-tools`, `cpio`, `u-boot-tools`, `jq`, `curl`, `wget` and the
  `modprobe loop` step — the same class of failures `8b21f3e` fixed for
  the image workflow). The smoke jobs now copy build-image.yml's "Install
  host tooling" step and APT-repo sanity check verbatim, with a comment
  pinning the invariant.

## [2026-08-17] — QEMU gate timeout configurable (`QEMU_TIMEOUT`, CI uses 300s)

### Fixed

- **`scripts/test-qemu.sh`** — the 120s wall-clock budget is now
  `QEMU_TIMEOUT` (default unchanged at 120). TCG emulation on a loaded CI
  runner ran ~4x slow: the guest reached `serial-getty@ttyPS0` at ~28s
  guest time and the hardcoded kill landed seconds before agetty printed
  `web888 login:`, false-failing the image gate right after the
  pre-publish smoke gate had passed the same boot on a quieter runner.
- **`.github/workflows/build-image.yml` / `scripts/ci/qemu-smoke-deb.sh`**
  — both CI gates now run with `QEMU_TIMEOUT=300`. The pass condition
  (login prompt on the serial log) is unchanged.

## [2026-08-17] — lean kernel config: 61% fewer modules, `KERNEL_LEAN=1` default

### Added

- **`scripts/gen-kernel-lean-fragment.py`** — generator that derives the
  lean config fragment from a full resolved `.config` (Debian armmp +
  web888 fragment, `KERNEL_LEAN=0 CONFIG_ONLY=1
  scripts/build-kernel-6.12.sh` first, then run the generator). Policy
  lives in the generator: ~90 master-switch kills, per-Kconfig-directory
  `=m` sweeps with keep-lists, exotic filesystem kills, and the
  `NET_VENDOR_*` sweep (CADENCE kept). Modelled on Armbian's
  `linux-zynq-legacy.config` strategy (SoC IP =y, peripherals =m,
  everything else off) but keeps USB breadth: USB serial/net/storage/UAS/
  audio/BT/WiFi/gadget/UVC all survive — users plug arbitrary dongles
  into the USB port.
- **`config/kernel-web888-6.12-lean.fragment`** — generated fragment,
  1854 disabled symbols. Module count 3467 → 1348 (-61%); deb 58 MB →
  25.6 MB. Headline kills: PCI ecosystem, DRM/FB/GPU, DVB (bonus: RTL-SDR
  users no longer fight the DVB driver blacklist), platform IIO (core +
  `XILINX_XADC` kept), ASoC (`SND_USB_AUDIO` kept), ATA/NVMe/MD/
  Infiniband/Xen/target/coresight/accessibility, exotic filesystems,
  MTD (no flash/MTD node in the dts), virtio (the QEMU gate uses
  cadence GEM + SD, no virtio devices), hwmon/input platform drivers.
  Kconfig subtleties encoded in the generator comments:
  `MEDIA_*_SUPPORT` are promptless under Debian's `EXPERT=y` and can
  only die via `MEDIA_SUPPORT_FILTER=y` + `MEDIA_CAMERA_SUPPORT=y`;
  `MODULE_SIG` is force-selected by `SECURITY_LOCKDOWN_LSM` (killed the
  Armbian way); `VIRTIO` resurrects via `VIRTIO_CONSOLE=y`/`VIRTIO_FS`/
  RPMSG selectors.

### Changed

- **`scripts/build-kernel-6.12.sh`** — `KERNEL_LEAN=1` (default) merges
  the lean fragment after the web888 fragment; `KERNEL_LEAN=0` restores
  the full Debian config. New asserts: masters-off list and USB
  keep-list `=m` checks, plus a resolved-module count print.
  `CONFIG_ONLY=1` stops after config verification (fast iteration).
- **`.github/workflows/build-kernel-deb.yml`** — preflight hash and push
  paths now cover the lean fragment and the generator. The ghost
  `config/kernel-web888-minimal.fragment` preflight entry is gone (see
  correction on the 2026-08-16 minimal-config entry below).

## [2026-08-17] — build-all.sh: skip bootgen/stock-blob/initramfs steps that no mode consumes

### Changed

- **`scripts/build-all.sh`** — three previously unconditional steps are now
  gated, so the `DEB_SOURCE=apt` CI image build no longer compiles or
  extracts anything outside the deb packages:
  - **step 3 (bootgen)** is skipped under `DEB_SOURCE=apt`. bootgen only
    feeds `build-bootbin.sh`, which build-all.sh runs exclusively in the
    `DEB_SOURCE=local` flow; under apt the boot.bin comes from the
    `web888-boot` deb.
  - **step 4 (stock FSBL/SSBL extraction)** is skipped under
    `DEB_SOURCE=apt` and under the `CHAIN=uboot FSBL=source` local default.
    The extracted blobs are only consumed by `build-bootbin.sh` (stub chain
    SSBL, `FSBL=stock` FSBL) and the manual dev tool
    `extract-ps7-init.py`.
  - **step 6 (initramfs)** no longer runs at all: `output/initramfs.cpio.gz`
    is only consumed by `build-bootbin.sh test` / `test-qemu.sh test`, and
    build-all.sh's mode mapping (uboot→uboot, stub→final) never produces
    test mode. Run `scripts/build-initramfs.sh` by hand before a manual
    test-mode gate.
- **`scripts/env-setup.sh`** — the "bootgen will be built by build-all.sh"
  note now says this only happens under `DEB_SOURCE=local`.

## [2026-08-17] — pre-publish QEMU smoke gate for the kernel and boot deb publishers

### Added

- **`scripts/ci/qemu-smoke-deb.sh`** — new pre-publish gate shared by
  `build-kernel-deb.yml` and `build-boot-deb.yml`. It builds a baseline
  card image the `DEB_SOURCE=apt` way from the *published* APT repo,
  overlays the freshly built deb into `work/rootfs` via chroot `dpkg -i`
  (dpkg, not apt — same-version debs are a silent no-op under apt),
  verifies the package payload (modules + `xilinx_devcfg`/`zynqsdr` for
  the kernel; the six `/usr/lib/web888-boot/` files for the boot deb),
  re-exports `output/zImage` resp. `output/u-boot.bin`, rebuilds the
  image, and requires `web888 login:` in the QEMU serial log
  (`scripts/test-qemu.sh uboot`).

### Changed

- **`build-kernel-deb.yml` / `build-boot-deb.yml`** — job chain is now
  preflight → build → smoke → publish; `publish` needs `smoke`. The smoke
  job is gated on `APT_REPO_ENABLED` like publish (no repo, no baseline to
  pull) and added `scripts/ci/qemu-smoke-deb.sh` to the push-path and
  preflight input lists. Until now the only QEMU gate lived in
  `build-image.yml`, which runs *after* the deb is published — a deb that
  broke boot was already installable via `apt upgrade` by the time the
  image build failed. The websdr/redpitaya publishers intentionally get no
  gate: userspace-only debs cannot break boot.
- **`docs/dev/github-ci-apt-repo.md`** (§1) — job topology table and smoke
  gate description; **`docs/dev/KNOWN-ISSUES.md`** (§5) — the smoke gate
  inherits the QEMU limitation of never executing the FSBL, so a broken
  FSBL inside `web888-boot` remains a hardware-gate-only catch.

## [2026-08-17] — image build: per-unit identity scrub, apt cache dropped, 1024 MB image

### Changed

- **`scripts/build-image.sh`** — the rootfs rsync into the image now
  excludes `/etc/machine-id`, `/var/lib/dbus/machine-id` (a byte-identical
  copy left behind by the chroot build), `/var/lib/systemd/random-seed`,
  `/var/cache/apt/*` and `/var/lib/apt/lists/*`. systemd mints a fresh
  machine-id and random-seed at first boot, so flashed cards no longer
  share one identity/entropy state; on-device `apt update` refetches the
  lists. Excluded (not deleted from `work/rootfs/`) so incremental rebuilds
  keep their apt cache.
- **`scripts/build-image.sh`** — image size `SIZE_MB` 2048 → 1024. The
  cleaned payload is ~495 MiB (518,616,076 bytes measured) against a
  ~895 MiB rootfs partition, and `web888-growroot` expands the partition to
  the card at first boot, so the only effect is faster `dd` flashing and a
  smaller `.img.xz` release asset. Must go back up if the payload ever
  exceeds ~850 MB.

## [2026-08-17] — image build rides out the APT-repo CDN publish race

### Fixed

- **`scripts/install-debs-apt.sh`** — right after a deb publish, the
  Cloudflare-fronted APT repo can briefly serve a stale `Packages.gz`
  against the new `Release` file, and apt hard-fails the whole image
  build (`E: Failed to fetch … File has unexpected size … Mirror sync in
  progress?`). `apt-get update` now retries 20 × 30 s (≈ one edge-cache
  TTL) before giving up. A CDN-side cache-bypass rule for `/apt/*` would
  remove the window entirely; noted in `docs/dev/github-ci-apt-repo.md`.

## [2026-08-17] — build-image push trigger no longer overlaps deb publishers

### Changed

- **CI — no more double-triggered image builds**: `build-image.yml`
  `on.push.paths` no longer lists `scripts/write-dtb.sh`,
  `scripts/build-kernel-6.12.sh` or `config/web888.dts`. Since the previous
  commit these files are inputs to the boot/kernel deb workflows only — the
  apt-mode image build never consumes them directly — so their changes reach
  the image via the publishers' `debs-published` dispatch. Listing them in
  both path filters made one push queue two image builds, and the
  push-triggered one could race a half-updated APT repo (red run, no
  release; the dispatch run then rebuilt green). Residual, accepted: a
  single commit touching both image-only and publisher-only paths still
  double-triggers — noise only, no declarative fix exists.

## [2026-08-17] — web888.dtb ships in the web888-boot deb; apt-mode image builds skip the kernel tree

### Changed

- **`web888.dtb` now ships inside the `web888-boot` deb payload**
  (`/usr/lib/web888-boot/web888.dtb`, version `2026.07-2`).
  `build-boot-deb.sh` compiles it via `write-dtb.sh` against the Debian
  6.12 kernel tree (fetched `FETCH_ONLY=1` — unpack only, no compile) and
  fails loudly if neither `work/linux-debian-6.12` nor `work/linux-xlnx`
  exists. `build-boot-deb.yml` gained that fetch step plus
  `config/web888.dts` / `scripts/write-dtb.sh` /
  `scripts/build-kernel-6.12.sh` in its trigger paths and preflight hash.
  The postinst now also installs the dtb onto the FAT `/boot` with the
  same temp-file+sync+rename+`.bak` flow, guarded by the `d00dfeed` dtb
  magic — on-device `apt upgrade` of web888-boot updates the dtb too.
- **Release notes** (`build-image.yml`) now state explicitly that existing
  users do not need to reflash: `apt-get update && apt-get upgrade` plus
  a reboot delivers the latest version.

### Removed

- **Kernel-source fetch from `DEB_SOURCE=apt` image builds**:
  `build-all.sh` step 5 no longer runs `FETCH_ONLY=1
  build-kernel-6.12.sh` in apt+uboot mode, and `build-image.sh` copies the
  dtb out of the deb payload (`/usr/lib/web888-boot/web888.dtb`) instead
  of recompiling it. Previously every image build downloaded ~130 MB of
  Debian kernel source and applied the full quilt patch series just to
  cpp+dtc one dts — `config/web888.dts` only includes `zynq-7000.dtsi`.
  The fetch now happens only in the rarely-run, hash-gated
  `build-boot-deb.yml` (and in local/`DEB_SOURCE=local` builds as before).

## [2026-08-17] — CI fix: bsdtar missing on image-build runners

### Fixed

- `build-image.yml` step 6/10 (initramfs) failed on ubuntu-24.04 runners
  with `Error: bsdtar required`: the "Install host tooling" apt list never
  included `libarchive-tools` (the Ubuntu package providing `bsdtar`, used
  by `scripts/build-initramfs.sh` to extract the busybox-static .deb).
  Added `libarchive-tools` to the list. `scripts/env-setup.sh` also lacked
  a `bsdtar` check entirely despite the script's error message pointing
  users there — added `need_cmd bsdtar libarchive` (Arch package name).

## [2026-08-17] — CI: flashable card-image releases (build-image.yml)

### Added

- **`.github/workflows/build-image.yml`** — builds the full flashable card
  image in CI with `DEB_SOURCE=apt bash scripts/build-all.sh` (all project
  debs come from the published APT repo — no local deb builds), gates on
  the QEMU uboot boot test (serial log must reach the `web888 login:`
  prompt), xz-compresses, and publishes a timestamped GitHub Release
  (`img-YYYYMMDD-HHMMSSZ`, asset `web888-debian-uboot.img.xz`).
  Triggers: `repository_dispatch` (debs-published) fired by every deb
  publish job after its gh-pages push — so any new deb release
  automatically refreshes the image release — plus a path-filtered push
  trigger for the image machinery itself and `workflow_dispatch`.
  `/releases/latest` always points at the newest image and the asset name
  is stable, so `.../releases/latest/download/web888-debian-uboot.img.xz`
  is a permalink. Old `img-*` releases are pruned (keep 5).

### Fixed

- `env-setup.sh` freestanding smoke test failed on ubuntu-24.04 runners:
  Ubuntu's armhf gcc defaults to Thumb-2 (r7 = frame pointer → "r7 cannot
  be used in 'asm'"), while Arch defaults to ARM mode. Added `-marm` to the
  smoke-test flags; mechanism reproduced and fix verified with the host
  cross-gcc (`-mthumb` fails with the exact CI error, `-marm` compiles +
  runs). This blocked `build-image.yml` step 1.

### Changed
  (`debs-published`) after pushing gh-pages (top-level permissions gained
  `actions: write` — repository_dispatch is one of the two events
  GITHUB_TOKEN may fire). Their workflow files are preflight hash inputs,
  so the push landing this change rebuilds every package once.

## [2026-08-16] — CI speed: minimal-config kernel + usrmerge-free websdr chroot

> **Correction (2026-08-17):** the kernel half of this entry never
> actually landed — `config/kernel-web888-minimal.fragment` was never
> committed, `build-kernel-6.12.sh` never grew `KERNEL_MINIMAL` logic,
> and the workflow timeout stayed at 330. The same goal is implemented
> for real by the 2026-08-17 lean-config entry above (different
> mechanism: generated `kernel-web888-6.12-lean.fragment` merged by
> default via `KERNEL_LEAN=1`, keeping USB peripheral breadth).

### Changed

- **`config/kernel-web888-minimal.fragment`** — stripped kernel config
  fragment (474 disabled symbols, 1089 lines, generated from the Ubuntu
  24.04 armhf config: no sound/media/GPU/RAID/NFS/thermal/LED/hwmon/…)
  that `build-kernel-6.12.sh` merges in when `KERNEL_MINIMAL=1`; the
  kernel CI workflow enables it (timeout-minutes 330 -> 120). Our drivers
  (xilinx_devcfg, zynqsdr) and the SDR IIO path stay on, of course.
- **`mk-websdr-chroot.sh`** — debootstrap now excludes `libgnutls30t64`
  and the leaf essentials (`usr-is-merged`, `usrmerge`, `e2fsprogs`,
  `hostname`, …); gnutls returns transitively via wget/chrony. This kills
  the `systemd -> systemd-dev -> usrmerge` chain whose postinst
  readlink/stat storms tar-choked noble's armhf binfmt for ~1h.
- **websdr/redpitaya workflows** — install `xz-utils` (xzcat for the
  upstream .tar.xz fetch); kernel workflow preflight hash now includes
  `config/kernel-web888-minimal.fragment`.

## [2026-08-16] — build-all.sh DEB_SOURCE=apt default: install debs from the APT repo

### Added

- **`DEB_SOURCE=apt|local` in `scripts/build-all.sh`** (default **apt**):
  apt mode skips every local deb build (steps 5 build, 8c/8e/8g/8h, 9,
  9b) and instead installs `linux-image-6.12.100-web888`, `web888-websdr`,
  `web888-redpitaya` and `web888-boot` from the CI-published APT repo via
  the new `scripts/install-debs-apt.sh` (policy-rc.d suppression +
  verifications mirroring the four local installers; exports
  `output/zImage`/`output/u-boot.bin` for `build-image.sh`/`test-qemu.sh`).
  The kernel SOURCE tree is still fetched (`FETCH_ONLY=1` guard in
  `scripts/build-kernel-6.12.sh`) because `write-dtb.sh` compiles
  `web888.dts` against it. `DEB_SOURCE=apt` requires the default
  `CHAIN=uboot KERNEL=6.12` (the repo only publishes that chain).
- **`scripts/setup-apt-repo.sh`** — idempotent APT repo setup for the
  image rootfs (vendored `resources/apt-repo/pubkey.asc` →
  `/usr/share/keyrings/web888.asc` + `sources.list.d/web888.list`);
  called unconditionally from `configure-rootfs.sh` so every image is
  repo-ready for on-device `apt` upgrades.
- **`resources/apt-repo/`** — vendored repo signing pubkey
  (ed25519 `31CE1BBDFA03BD9EEC625C7FC5D4169E3C0896E3`) + PROVENANCE.md.

### Changed

- `scripts/build-image.sh`: uboot mode no longer requires
  `output/boot-uboot.bin` (never read there — the FAT `boot.bin` comes
  from the deb payload); only `output/zImage` is required.

## [2026-08-17] — CI first-live-run fixes (day 2)

### Fixed

- **`scripts/ci/check-deps.sh`** — ALL mode exited 1 even when every tracked
  library resolved: the loop's last statement `[[ -n $pairs ]] && echo` was
  false for the trailing lib-less keys (frpc/noip-duc), and that false status
  became the script's exit status, failing the upstream-watch check job.
  Replaced with an `if` statement. Verified locally against the cdn-aws
  trixie armhf indices: all 23 tracked libraries resolve.
- **`scripts/build-kernel-6.12.sh`** — silent zero-deb on GNU make 4.3
  (ubuntu-24.04 CI): kernel-package's generated `debian/rules` computes
  `all-packages = $(shell dh_listpackages)` and dh_listpackages filters by
  `DEB_HOST_ARCH`; the included `debian/deb-env.vars` exports it, but make
  4.3 (unlike 4.4+) does not propagate makefile-level exports into
  `$(shell)` expansions, so the armhf stanzas were all filtered out and the
  recipe ran zero dh_* commands — green build, no deb. Now the script passes
  `DEB_HOST_ARCH=armhf DEB_HOST_GNU_TYPE=arm-linux-gnueabihf` in the make
  environment. Verified in a noble chroot (make 4.3): the full dh_* chain
  runs and `linux-image-6.12.100-web888` is produced. Also: the final
  `mv work/linux-image-*.deb` is no longer `|| true`-silent, a verify-step
  assertion fails the build if no linux-image deb exists, and the kernel
  workflow's artifact upload is `if-no-files-found: error`.

## [2026-08-16] — GitHub Actions CI: cloud-built debs + flat APT repo on GitHub Pages (research Part 1)

### Added

- **`.github/workflows/`** — six workflows. `build-kernel-deb`,
  `build-websdr-deb`, `build-redpitaya-deb` and `build-boot-deb` trigger
  on pushes to `master` filtered by per-package path globs (a rebuild
  only runs when the related code actually changed) plus
  `workflow_dispatch`; each has a `build` job (ubuntu-24.04, cross for
  the kernel, armhf qemu chroot for userspace — same scripts as local
  builds) and a `publish` job that updates the flat APT repo on the
  `gh-pages` branch. `build-thirdparty-debs` builds libacars / dumphfdl
  / frpc / noip-duc and is also a reusable workflow (`workflow_call`).
  `upstream-watch` runs daily and watches TWO kinds of change:
  upstream releases of dumphfdl/libacars/frp/noip-duc against
  `packaging/*/upstream.pin`, and trixie armhf refreshes of each
  package's tracked runtime libs (`scripts/ci/check-deps.sh` against
  `packaging/deps-snapshot.conf`, state in
  `packaging/deps-snapshot.txt` — kept at `packaging/` root so it
  matches no per-package push filter). Lib refreshes bump `pkgrev:` in
  the third-party pins and rebuild our own debs via `workflow_call`,
  so all users (fully-upgraded or not) always get installable,
  correctly-versioned packages. Pin/state bumps are committed and
  rebuilds invoked via `workflow_call` (GITHUB_TOKEN pushes cannot
  trigger the path-filtered workflows).
- **`packaging/deps-snapshot.conf` / `deps-snapshot.txt`** — tracked
  runtime libs per package (soname-versioned names verified against the
  real trixie armhf archive, including the t64 renames
  `libcurl4t64` / `libgps30t64` / `libfdk-aac2t64`) and the recorded
  current versions.
- **`scripts/ci/`** — `update-apt-repo.sh` (flat repo maintenance:
  `dpkg-scanpackages --multiversion`, `apt-ftparchive` Release, GPG
  `InRelease`/`Release.gpg`, `pubkey.asc`, keep-4 pruning),
  `stamp-changelog.sh` (`+ci<run>` version suffixes so apt upgrades are
  monotonic),   `mk-build-chroot.sh` (generic trixie armhf qemu chroot),
  `build-thirdparty-deb.sh`, `check-upstream.sh`, `check-deps.sh`
  (current trixie armhf versions of tracked runtime libs from the
  main/contrib/non-free Packages indices, daily-cached).
- **`packaging/{libacars,dumphfdl,frpc,noip-duc}/`** — third-party
  packages with `upstream.pin` + `PROVENANCE.md`: libacars 2.2.1 and
  dumphfdl 1.7.0 built from pinned upstream tags in the armhf chroot
  (debian/ adapted from ka9q/libacars and szpajder/dumphfdl@master
  7b78d5b), frpc 0.71.0 repacked from the official `linux_arm_hf`
  release tarball (sha256-verified, plus systemd unit and
  `/etc/frp/frpc.toml` conffile — trixie's Go 1.24 is too old to build
  frp 0.71 from source), noip-duc 3.3.0 official armhf deb republished
  verbatim (proprietary — redistribution caveat in its PROVENANCE.md).
- **`docs/dev/github-ci-apt-repo.md`** — CI architecture, one-time
  GitHub setup (secrets `APT_REPO_GPG_PRIVATE_KEY` /
  `APT_REPO_GPG_PASSPHRASE` / `APT_REPO_GPG_KEY_ID`, repo variable
  `APT_REPO_ENABLED=true`, Pages "deploy from branch: gh-pages", custom
  domain `web888.steamedfish.org`), and the user-side sources.list
  snippet
  (`deb [arch=armhf signed-by=...] https://web888.steamedfish.org/apt/ ./`).
  The repo is confined to the `apt/` subdirectory of gh-pages so the site
  root stays free for a project homepage; the publisher is incremental
  and never touches files outside `apt/` (root `.nojekyll` excepted).

### Changed

- **`packaging/web888-websdr` 2026.730-9** — new Depends: `dumphfdl`,
  `noip-duc`, `frpc` (served from our own APT repo).
- **`scripts/build-fsbl.sh`** (and audit of the other build scripts) —
  `NEWLIB_SYSROOT` env override + native-newlib link probe so the Ubuntu
  `gcc-arm-none-eabi` + `libnewlib-arm-none-eabi` toolchain works;
  the local Arch flow is unchanged.
- **`scripts/mk-websdr-chroot.sh` + `scripts/ci/mk-build-chroot.sh`** —
  both chroots now run `apt-get update` + `apt-get full-upgrade` on the
  create AND the reuse path, so every build compiles against the
  current trixie archive and `${shlibs:Depends}` `>=` minimums match it
  (dependency versioning policy in `docs/dev/github-ci-apt-repo.md`).

### Not yet (Part 2+)

- QEMU boot gate in CI before web888-boot publishes; image build
  consuming the APT repo; on-device `web888-repo` keyring/sources deb.
  The workflows land on branch `ci/apt-repo` and go live after the
  one-time GitHub-side setup in `docs/dev/github-ci-apt-repo.md`.

## [2026-08-16] — CI first-live-run fixes (boot/kernel workflows, publish jobs)

### Fixed

- **`build-kernel-deb.yml`** — pinned `hendrikmuhs/ccache-action` to
  `@v1.2` (the `@v4` tag does not exist; the job failed at "Set up job"
  before any step ran).
- **All five publish jobs** — the commit-message deb glob still read
  `./*.deb`; after the apt/ subdir migration the debs live in `apt/`,
  which would have failed every publish once enabled.
- **`scripts/ci/update-apt-repo.sh`** — two first-publish fixes found by the
  very first live publish job: absolutize `REPO_DIR` before the script
  `cd`s into the apt/ subdir (the root-level `.nojekyll` touch otherwise
  resolved relative to the subdir and died with ENOENT), and `gzip -9kf`
  instead of `-9k` so re-publishing onto an existing gh-pages checkout
  overwrites `Packages.gz` instead of failing on it. Verified locally with
  a 3-round idempotency smoke test (stubbed apt-ftparchive).
- **All five publish jobs** — the CI-scripts checkout now pins
  `ref: master` instead of the trigger sha. A fix to publish tooling
  (like the two above) must not require rebuilding every package just to
  carry a new `update-apt-repo.sh`; build jobs still check out the
  trigger sha for reproducibility.
- **`config/u-boot/web888.fragment`** — disable
  `CONFIG_TOOLS_MKEFICAPSULE`: the EFI capsule host tool needs gnutls
  headers (present on the Arch build host, absent on the ubuntu-24.04
  runner — `make tools` died 12 s in). Host-only tool; `u-boot.bin`
  is unchanged. Verified in a fresh-clone host rebuild.
- **`packaging/libacars/debian/not-installed`** (new) — upstream CMake
  installs `usr/share/doc/libacars-2/*.md` that no `.install` claims;
  dh_missing errors on unclaimed files at compat 13. Declared
  intentionally-not-installed (license text lives in debian/copyright).
- **apt/debootstrap retries + CDN switch** — deb.debian.org (Fastly)
  repeatedly reset connections mid-fetch from GitHub runners
  ("Connection reset by peer", two runs in a row), failing whole chroot
  builds. All workflows now use the official AWS CloudFront CDN
  (`cdn-aws.deb.debian.org`) as DEBIAN_MIRROR; both chroot scripts write
  an `Acquire::Retries "10"` dropin into the chroot (covers every
  in-chroot apt call, both create and reuse paths) and wrap debootstrap
  itself in a 3-attempt retry loop whose cleanup refuses to run when
  unexpected child mounts exist (AGENTS.md scratch-chroot rule);
  runner-host apt-get calls in all workflows get
  `-o Acquire::Retries=3`.
- **`scripts/ci/build-thirdparty-deb.sh`** — the dumphfdl dep-install
  step used `find -exec cp {} dir/ +`; GNU find requires `{}` to be the
  LAST argument before `+` and aborts with "missing argument to -exec".
  Fixed to `cp -t dir/ {} +` (verified locally with GNU find).
- **`scripts/build-fsbl.sh`** — the native-newlib probe linked a hosted
  `int main`, which needs crt0.o (libgloss) that Debian/Ubuntu's
  arm-none-eabi newlib does not ship; the probe therefore misfired on the
  CI runner and demanded the Arch-only sysroot. Now probes freestanding
  (`-nostartfiles`, own `_start`) — the way the FSBL itself links. Also
  pass `SHELL=/bin/bash` to make: the vendored Xilinx FSBL Makefiles use
  non-POSIX `[ a == b ]`, which dash (Ubuntu `/bin/sh`) rejects — the
  `if` goes false, the `make -C ../misc` BSP build is silently skipped,
  and the src compile dies on a missing `xparameters_ps.h`. GNU make
  ignores the SHELL env var on Unix but honors it on the command line.

## [2026-08-16] — Bootloader shipped as a deb (web888-boot); build-all is now fully deb-driven

### Added

- **`packaging/web888-boot/` + `scripts/build-boot-deb.sh`** — new
  `web888-boot` 2026.07-1 package (§2.8 of
  `docs/dev/github-ci-apt-repo-research.md`, implemented). Payload: the
  uboot-chain artifacts — `boot-uboot.bin` (as `boot.bin`), `fsbl.bin`,
  `u-boot.bin`, rendered `boot.scr`, and `uEnv.txt` — staged under
  `/usr/lib/web888-boot/`. The postinst installs onto the vfat `/boot`
  only when it is safe to do so: skips when `/boot/boot.bin` is absent
  (build-chroot / initramfs-safe), skips when `/boot` is not vfat,
  validates the Zynq sync word (`0xAA995566` LE @ 0x20) before writing,
  installs via temp-file + `sync` + rename keeping one
  `boot.bin.bak`/`boot.scr.bak` generation, and never overwrites an
  existing `uEnv.txt` (the user's on-device kernel-update knob).
- **`scripts/install-boot-deb.sh`** — installs the freshly built
  web888-boot deb into the rootfs chroot (same pattern as the kernel
  installer); the postinst deliberately skips there.
- **`build-all.sh`** — new step 9b rebuilds web888-boot when packaging or
  payload inputs change; new step 9c installs it into the rootfs.
- **`flash-image.sh` payload gate** — refuses to flash an image whose
  rootfs lacks the web888-boot payload (checked via a read-only
  `ro,noload` loop mount; `noload` is required because QEMU boot tests
  leave a dirty ext4 journal).

### Changed

- **`scripts/build-image.sh`** — no longer copies bootloader files from
  `output/`: the FAT partition is populated from the installed payload
  (`work/rootfs/usr/lib/web888-boot/`), and the boot.scr regeneration
  step is gone (the deb payload is the single source of truth). The FAT
  `boot.scr` is byte-identical in script data to the payload (mkimage
  header timestamp aside).

### Verification

- postinst dry-run matrix (fresh install, upgrade with .bak rotation and
  uEnv.txt preservation, refusal to write a corrupted payload), QEMU boot
  of the exact deb `boot.bin` payload, on-device postinst execution, full
  `build-all.sh` image rebuild with payload and FAT parity checks, QEMU
  gate on the resulting image. Freshly-flashed image hardware boot is
  pending.

## [2026-08-16] — build-redpitaya-deb.sh could sentinel-check a stale deb

### Fixed

- **`scripts/build-redpitaya-deb.sh`** — the newest-deb selection used
  `find | head -1` (inode order), so leftover debs from earlier versions
  in `output/redpitaya/` could be sent through the artifact sentinels
  instead of the one just built. Now picks the newest by mtime via
  `ls -t | head -1`, matching `build-websdr-deb.sh`.

## [2026-08-16] — build-image.sh uboot mode no longer requires a stub-chain dtb leftover

### Fixed

- **`scripts/build-image.sh`** — the input-presence check demanded
  `output/web888.dtb` for every mode with the hint "(run build-bootbin.sh
  uboot)", but build-bootbin.sh's uboot branch never produces that file (it
  packs only FSBL + u-boot.bin into boot-uboot.bin and exits), while
  build-image.sh's own uboot block regenerates the dtb via write-dtb.sh
  *after* the guard. The check only ever passed thanks to a leftover dtb
  from a stub-chain (test/final) build; a from-scratch `output/` died at
  step 10 of build-all.sh. The dtb requirement now applies to test/final
  only (they embed the bootargs-carrying dtb in boot.bin); uboot mode
  regenerates it.

## [2026-08-15] — build-all.sh auto-clones pinned U-Boot too (last from-scratch gap)

### Fixed

- **step 8g U-Boot** — same from-scratch gap family as websdr/redpitaya:
  `build-uboot.sh` assumed `work/u-boot` was pre-cloned by hand
  ("clone u-boot v2026.07 first", "pinned in P0"), so a fresh checkout died
  at 8g/10. Added `config/u-boot/upstream.pin` (mainline v2026.07, pinned
  to commit `ece349ade2973e220f524ce59e59711cc919263f` — the annotated
  tag object `5b7003b7dd0f…` dereferenced; new `dir: work/u-boot` field
  overrides the default `work/<name>-src` layout), taught
  `scripts/fetch-upstream-src.sh` the `dir:` field and the `u-boot`
  argument, wired the fetch into `build-all.sh` 8g, and pointed
  `build-uboot.sh`'s header + error message at the pin/fetcher.
  Verified: fresh `work/u-boot` clone checks out the pinned commit with
  `arch/arm/mach-zynq` present; exercised by the 2026-08-15 full run.

## [2026-08-15] — install scripts now install the NEWEST built deb (were silently picking a stale one)

### Fixed

- **`scripts/install-websdr.sh` / `scripts/install-redpitaya.sh` deb
  selection** — the websdr installer picked `$ls | head -1` (lexical
  order → the OLDEST deb once `output/websdr/` accumulates builds: with
  `2026.730-2,-5,-6,-7,-8` present it selected the Aug 6 `-2` build), and
  the redpitaya installer used `find | head -1` (arbitrary directory
  order). Both now `find … | sort --version-sort | tail --lines=1`. The
  md5 fsys-tarfile guard cannot catch this — it compares the rootfs
  against the *same wrongly-selected deb*. Verified against the real
  output dirs plus a simulated `-2/-5/-8/-10` dir; exercised end-to-end
  by the 2026-08-15 full `build-all.sh` run (steps 8d/8f).

## [2026-08-15] — build-all.sh auto-clones the pinned websdr/redpitaya upstream trees

### Added

- **`scripts/fetch-upstream-src.sh`** — new helper, `fetch-upstream-src.sh
  <websdr|redpitaya>`: reads `config/<name>/upstream.pin` and, when
  `work/<name>-src` is missing, clones the pinned upstream with a shallow
  fetch-by-SHA (GitHub allows fetching any reachable commit; same shallow
  pattern as the bootgen/linux-xlnx clones in `build-all.sh`), checks out
  the pinned commit, then initialises and verifies the pinned websdr
  submodules (`externals/dumphfdl`, `pkgs/jsmn`, `pkgs/utf8`). Idempotent:
  a tree already at the pinned commit is left untouched; a tree at a
  DIFFERENT commit errors out instead of being silently rewritten.

### Fixed

- **`scripts/build-all.sh` from-scratch reproduction gap** — steps 8c/8e
  hard-failed on a fresh checkout with `error: work/websdr-src missing (run
  upstream clone first)`: the orchestrator auto-fetched the kernel and
  bootgen but never the two pinned application source trees, and the manual
  clone step was documented nowhere (the build only ever worked on machines
  where `work/websdr-src` / `work/redpitaya-src` had been cloned by hand).
  `build-all.sh` now runs `fetch-upstream-src.sh websdr|redpitaya` at the
  start of steps 8c and 8e; `docs/user/building.md` documents the helper in
  the manual per-step listing. Verified: fresh clones land exactly on the
  pinned commits (submodule SHAs included), re-runs are a no-op, and the
  pin gates in `build-websdr-deb.sh` / `build-redpitaya.sh` pass.

## [2026-08-15] — Fix build-all.sh abort: comment apostrophe truncated the rootfs chroot script

### Fixed

- **`scripts/configure-rootfs.sh`** — an apostrophe in the admin-console
  comment added with the console-tooling install (`the websdr admin
  page's console tab`, plus a second one in `console's bash`) terminated
  the single-quoted `sh -c '...'` chroot block at line 88 halfway
  through: the chroot ran only the truncated head (through the first apt
  install), while the second install (`htop tmux curl rsync
  bash-completion`, line 121) ran as *outer bash on the Arch build host*
  — where `apt-get` does not exist — aborting `build-all.sh` with
  `configure-rootfs.sh: line 121: apt-get: command not found`. The
  failure was invisible to `bash -n` (the script remained syntactically
  valid bash). Comments reworded without apostrophes and an NB warning
  added; the other seven `sh -c`/`bash -c` blocks in `scripts/` audited
  clean. Verified: the pre-fix script reproduces the exact error under a
  fake-sudo harness while the fixed one executes entirely inside the
  chroot, and a real re-run of `configure-rootfs.sh` now completes (all
  package groups + service enables; htop/tmux/curl/rsync/
  bash-completion/firmware/wifi all `install ok installed`).

## [2026-08-15] — build-all.sh FSBL knob (source-built FSBL by default, end to end)

### Added

- **`scripts/build-all.sh`** — new `FSBL=source|stock` knob (default
  `source`), validated up front and exported to `build-bootbin.sh`. New step
  8h runs `build-fsbl.sh` when `FSBL=source`, with the same stale-artifact
  skip pattern as the deb steps (rebuilds when `output/fsbl/fsbl.bin` is
  missing or any vendored input under `resources/reference/embeddedsw-zynq-fsbl`,
  `resources/reference/redpitaya-fsbl-hooks`, or `scripts/build-fsbl.sh`
  itself is newer). The final `DONE` line now reports `fsbl=$FSBL`.
  Verified: `FSBL=stock build-bootbin.sh uboot` → 953,336 B boot.bin;
  default source path → 969,720 B; invalid values rejected with exit 1.
- **`docs/user/building.md`** — boot-chain table, knobs table, DONE example,
  and the per-step listing updated for the source-built FSBL default and the
  new step 8h.

## [2026-08-15] — Doc sync for final-review minors M1-M3 (FSBL provenance, bootbin header comments, plan as-built notes)

### Changed

- **`resources/README.md`** — stock boot.bin "Why it is required" rewritten:
  the FSBL is now built from source by default (`FSBL=source` — vendored
  embeddedsw @ `xilinx_v2023.1` + RaspSDR hooks); the stock binary is still
  needed as the SSBL-stub extraction source, the ps7_init-array extraction
  source, and the `FSBL=stock` escape hatch.
- **`scripts/build-bootbin.sh`** — stale header comments updated: line 2 now
  says "source-built FSBL (default) or stock FSBL+SSBL"; the `uboot` mode
  line drops the "stock" qualifier (comments only, no code change).
- **`docs/dev/fsbl-source-build-plan.md`** — as-built annotations on the
  historical plan: 21 ps7_init arrays (incl. post_config/debug, vs the
  planned 15) and `patch -p0` (vs `git apply`, no `a/`/`b/` prefixes);
  Task 1-4 + 6 checkboxes marked complete (Task 5 stays unchecked — no
  Vivado).

## [2026-08-15] — Documentation sync for the source-built FSBL (FSBL source build, task 6)

### Changed

- **Docs synced to the `FSBL=source` default** (plan
  `docs/dev/fsbl-source-build-plan.md` now marked IMPLEMENTED 2026-08-15,
  Tasks 1-4+6 done, Task 5 skipped — no Vivado):
  - `docs/research/bootbin-repack-spec.md` — FSBL provenance in the boot
    flow, repack-contract table, and BIF template now point at
    `output/fsbl/fsbl.bin` (source-built default); new paragraph
    documenting the source-FSBL deltas for the EEPROM env @0x1800
    (`refclock=` now consumed).
  - `docs/research/hardware-facts.md` — boot-chain FSBL bullet now
    documents the source-built FSBL (provenance, 21/21 ps7_init array
    byte-match, hardware-verified 2026-08-15) and its deliberate deltas
    (MIO49 HIGH / MIO10 LOW, `refclock=` honored); env bullet notes the
    hooks consume `refclock=`.
  - `docs/dev/KNOWN-ISSUES.md` §5 — QEMU-gate bullet extended: QEMU never
    executes the FSBL (`-device loader` direct-boots U-Boot, DDR
    unmodeled), so the source FSBL is verified by the hardware battery
    only.
  - `docs/dev/TODO.md` — **F1 checked off** (done 2026-08-15 via the
    extraction path); legacy HSI sub-items annotated as
    superseded/optional provenance pass.
  - `docs/user/usage.md` — new section "Reference clock override (EEPROM
    `refclock=`)": user-visible behavior change — the boot-time hooks now
    honor `refclock=` and drive MIO49/MIO10 (fulfills the documentation
    promise in the Task 3 entry below).
  - `README.md` / `README.zh-CN.md` — "stock FSBL" mentions updated to
    the source-built FSBL (both languages kept in sync).

### Fixed

- **`xparameters.h` (web888 FSBL BSP) SCUWDT HIGHADDR typo** —
  `XPAR_PS7_SCUWDT_0_HIGHADDR` was `0xF80070FFU`, now `0xF8F006FF`
  consistent with the zc702 BSP in the same tree (SCUWDT is unused by the
  FSBL build; correctness hygiene only).
- **`embeddedsw-zynq-fsbl/PROVENANCE.md`** — notes that
  `lib/sw_services/xilrsa/src` ships as an upstream PREBUILT
  `librsa.a`/`librsa_armcc.a` plus headers (no C sources), vendored
  as-is and only linked if RSA authentication is enabled (the web888
  build does not enable it).

## [2026-08-15] — Source-built FSBL becomes the default (FSBL source build, tasks 4 step 5 + 6)

### Changed

- **`FSBL=source` is now the default** in `scripts/build-bootbin.sh`:
  every boot.bin built from now on carries the source-built FSBL
  (Xilinx embeddedsw `zynq_fsbl` @ `xilinx_v2023.1` `86f54b77` + RaspSDR
  Red Pitaya hooks @ `da1a7e3a`, ps7_init arrays extracted from the stock
  FSBL binary and byte-verified). `FSBL=stock` stays as the escape hatch.
- **Hardware-verified 2026-08-15** on the live device with an
  `FSBL=source` image (full battery, stock card untouched as rollback):
  booted to Debian; MAC `ce:cf:3f:f6:d5:1b` == EEPROM @0x10; MIO49 driven
  HIGH + MIO10 driven LOW matching the hooks; WebSDR live and streaming
  (proves Si5351 CLK0 122.88 MHz config via the hooks);
  `memtester 350M 1` — all 16 sub-tests passed, zero failures, no OOM;
  dmesg clean (zero error/fail/warn).
- **Deliberate behavior deltas vs the stock FSBL** (documented in
  `docs/research/hardware-facts.md` and `docs/user/usage.md`):
  - MIO49 (CLK_REF) is driven HIGH at boot = internal TCXO select;
    MIO10 (HF_VHF) driven LOW. The stock FSBL predates the hooks' GPIO
    commits and left these lines floating.
  - The EEPROM `refclock=` env is now consumed by the hooks to override
    the Si5351 reference frequency (default 24,576,000 Hz). The stock
    FSBL ignored it.
  - MAC is still read from the EEPROM (0x10) — same end result as stock
    via U-Boot, now also set by the FSBL hooks themselves.

## [2026-08-15] — Opt-in FSBL=source switch for boot.bin packing (FSBL source build, task 4)

### Changed

- `scripts/build-bootbin.sh` — new `FSBL=stock|source` env switch
  (**default stays `stock`** pending hardware verification): selects the
  `[bootloader]` partition between `work/stock/fsbl.bin` and the
  source-built `output/fsbl/fsbl.bin` (error hints at
  `scripts/build-fsbl.sh` when missing), and feeds the matching byte
  length to the boot-header patch (words 0x34/0x40 + header checksum).
  Verified: a default-path rebuild's bootloader region (header + stock
  FSBL) is byte-identical to the previously built stock `boot-uboot.bin`;
  `FSBL=source` builds (both `uboot` and stub modes) pack the source
  FSBL with header words 0x34/0x40 = 131092 and a valid checksum;
  invalid `FSBL` values are rejected with an error.
- `scripts/env-setup.sh` — added `arm-none-eabi-gcc` and
  `arm-none-eabi-objcopy` to the toolchain check (both required by
  `scripts/build-fsbl.sh`); host detection confirmed OK
  (gcc 16.1.0, objcopy 2.47).
- QEMU gate result (task 4, step 2): `scripts/test-qemu.sh uboot` with
  the source-FSBL `boot.bin` injected into the image FAT — **pass**
  (login prompt reached). Caveat: the gate direct-boots U-Boot via
  `-device loader`, skipping BootROM+FSBL, so it structurally cannot vet
  the FSBL; it covers the U-Boot→kernel handoff only. A separate
  no-loader boot-from-SD attempt (BootROM → FSBL in QEMU) produced zero
  serial output within 60 s for BOTH the source and the stock FSBL
  (control) — QEMU does not model the Zynq DDR controller, so FSBL
  execution cannot be validated in QEMU at all. **The hardware flash
  test is the real gate for the source FSBL** (task 4, step 4).

## [2026-08-15] — Source-built FSBL for web888 with RedPitaya hooks (FSBL source build, task 3)

### Added

- `scripts/build-fsbl.sh` — reproducible FSBL build: rsyncs the vendored
  embeddedsw zynq_fsbl tree to `work/fsbl/`, overlays the RedPitaya hooks
  (`red_pitaya_fsbl_hooks.c` into `src/`, `fsbl.patch` applied with
  patch(1)), builds with `make BOARD=web888` against the project-local
  newlib sysroot (`.tmp/newlib/`), and emits `output/fsbl/fsbl.bin`
  (131092 bytes) + `fsbl.elf`, failing if the binary exceeds 192 KiB.
  Idempotent; forces `-j1` (Xilinx makefiles race under parallel make).
- `resources/reference/embeddedsw-zynq-fsbl/lib/sw_apps/zynq_fsbl/misc/web888/`
  — web888 board BSP dir: `xparameters.h` (adapted from zc702 for the
  stock clock/clocking decode: CPU 667 MHz, UART0 stdin/stdout @100 MHz,
  UART1, SDIO0 @100 MHz, ENET0 125 MHz RGMII, I2C0, QSPIPS, XADCPS),
  `ps7_init.c` assembled from the Task 2 extracted data arrays (all 21
  arrays verbatim, DDRIOB 0x800 quirk preserved) + zed skeleton,
  plus `ps7_init.h`, `bspconfig.h`, `inbyte.c`, `outbyte.c`,
  `drivers.txt` (15 drivers). Build verified: all 15
  `ps7_*_init_data_*` symbols in the elf; all 21 arrays byte-identical
  to the stock blob (`.data` section compare, 21/21); RedPitaya hook
  strings present ("GPIO LookupConfig Failed", "User RedPitaya
  Bootloader start", ...), Xilinx FSBL banner absent.
- `resources/reference/redpitaya-fsbl-hooks/` — vendored
  `red_pitaya_fsbl_hooks.c` + `fsbl.patch` from
  RaspSDR/red-pitaya-notes @ da1a7e3a (Si5351 clock init + MAC-from-
  EEPROM hooks replacing the Xilinx banner), with `PROVENANCE.md`.

## [2026-08-15] — ps7_init tables extracted from stock FSBL binary (FSBL source build, task 2)

### Added

- `scripts/extract-ps7-init.py` — extracts, validates, decodes and
  re-emits the `ps7_init_*` register-init tables embedded in the stock
  FSBL (`work/stock/fsbl.bin`). Finds all 21 arrays (5 groups × 3
  silicon versions + post_config/debug; the `ddr` groups are not
  SLCR-anchored and are located via their DDRC start sequence),
  verifies "exactly 15 SLCR-anchored arrays" per the extraction spec,
  and emits (into gitignored `.tmp/ps7-init/`) `ps7_init_data.c` in the
  exact embeddedsw `EMIT_*` macro format, `arrays.bin`, `manifest.h`,
  and a fully decoded `decode.txt` with UG585 register/field names.
  Cross-checks: MIO mux-selects vs `work/redpitaya-src/cfg/red_pitaya.xml`
  (pin assignments/bank voltages/pullups parsed programmatically from the
  xml; all pass; USB0 pullup delta recorded) and RMW-folded DDRC/DDRP/DDRIOB
  diff vs u-boot `zynq-zybo-z7/ps7_init_gpl.c` (56 identical / 34
  differ — 16-bit bus, timing, DDRIOB and Vref differences analysed).
  Host-gcc round-trip harness byte-compares every emitted array against
  the binary: 21/21 byte-identical.
- `docs/research/ps7-init-stock-analysis.md` — full analysis: opcode
  encoding found in the stock binary (deviation from the initially
  assumed triplet format), array inventory with offsets, clock
  configuration (CPU 667 MHz, DDR3 533 MHz, 16-bit bus), MIO/DDRC
  cross-check results, MT41J-vs-MT41K voltage evidence (recorded, not
  decided), round-trip method and result, and Task 3 usage notes.

## [2026-08-15] — Vendored Xilinx embeddedsw zynq_fsbl subset (FSBL source build, task 1)

### Added

- `resources/reference/embeddedsw-zynq-fsbl/` — trimmed vendored copy of
  Xilinx `embeddedsw` @ tag `xilinx_v2023.1` (commit
  `86f54b77641f325042a1101fead96b2714e6d3ef`, MIT license): the
  `lib/sw_apps/zynq_fsbl` application, `lib/bsp/standalone/src`,
  `lib/sw_services/{xilffs,xilrsa}/src`, and the 15
  `XilinxProcessorIPLib` PS drivers the zynq_fsbl BSP build pulls in.
  First step toward replacing the stock binary FSBL inside
  `resources/stock/web888-boot.bin` with a source-built one. Upstream,
  license, trimmed-path list, and build-environment caveats (Arch
  split-package newlib injection via `CPATH` + `--sysroot` LINKER
  override, serial-make requirement) are documented in the tree's
  `PROVENANCE.md`.
- Smoke test (`BOARD=zc702`, host `arm-none-eabi-gcc` 16.1.0):
  `fsbl.elf` builds with zero source changes and no warning demotions —
  text 94,961 / data 12,540 / bss 76,604 bytes (total 184,105, under the
  200 KB sanity bound); tree diff vs upstream sparse checkout stays empty
  after `make clean`.

## [2026-08-15] — Research doc restructured: APT repo first, image build as its consumer

### Changed

- `docs/dev/github-ci-apt-repo-research.md`: swapped Part 1/Part 2 — the
  GitHub-hosted APT repository is now presented as the foundation (Part 1),
  and the GitHub Actions image build as its consumer (Part 2). Once kernel /
  websdr / redpitaya / third-party debs are in our own repo, the image build
  degenerates to debootstrap + `apt install` + assembly (new §2.7).
- Added §2.8 (U-Boot/boot.bin as a deb): feasible and simpler than on most
  boards — in the `uboot` chain `boot.bin` is only FSBL+U-Boot and the FAT
  partition is mounted at `/boot` in the live system
  (`configure-rootfs.sh` fstab), so a deb install is a plain file copy
  (Raspberry Pi `raspberrypi-bootloader` model). Caveats recorded: brick
  risk (QEMU gate must precede deb publishing), stock-FSBL redistribution
  (same review as the FPGA stack), stub chain excluded (kernel embedded in
  boot.bin). Fallback: keep U-Boot build inside the image job.
- Job topology (§2.4) updated: `debs` job publishes, `image` job consumes,
  `apt-repo` job updates the repo from release assets (NoPorts pattern).
- Open decisions list gained the web888-boot deb question; redistribution
  review now explicitly covers the stock FSBL inside `boot.bin`.

## [2026-08-15] — dumphfdl existing-repo check (research supplement)

### Added

- `docs/dev/github-ci-apt-repo-research.md` §2.7: verified that no
  existing Debian/Ubuntu APT source (official archive, PPA, deb-get)
  ships `dumphfdl` or `libacars >= 2.1.0` — Repology shows only
  AUR/Nix/openSUSE-RPM channels — so we must build and publish both
  ourselves (openSUSE `hardware:sdr` is RPM-only, no armhf deb).

## [2026-08-15] — third-party debs in the GitHub-hosted APT repo (research supplement)

### Added
- `docs/dev/github-ci-apt-repo-research.md`: new §2.7 covering self-built
  third-party debs (e.g. dumphfdl) in the same APT repo — feasible,
  built in our trixie armhf chroot so `Depends:` matches the shipped
  libraries (fixes the stale stock-source builds), with upstream pinning,
  versioning, and licensing notes; added a corresponding open decision
  (package inventory + pinning policy).

## [2026-08-15] — GitHub CI + APT repository feasibility research

### Added
- `docs/dev/github-ci-apt-repo-research.md` — research-only document
  (no implementation) answering two questions with official docs,
  changelog entries, and production reference repos:
  - **GitHub Actions image build + tag-triggered releases: feasible.**
    Everything in `build-all.sh` runs on `ubuntu-24.04` hosted runners
    (4 CPU/16 GB/14 GB SSD, public repos free): cross toolchain via apt,
    armhf debootstrap under qemu-user-static/binfmt (proven by
    Eugeny/tabby), losetup image assembly (proven by DietPi, systemd,
    RROrg/rr). Cold build ≈ 2–4 h fits the 6 h job cap with ccache +
    rootfs caching and a 4–5 job split. Images must ship xz-compressed
    (release assets strictly < 2 GiB). Main risk flagged: redistribution
    of the closed FPGA/bitstream stack in public release artifacts needs
    review before enabling public releases.
  - **Fully GitHub-hosted APT repository: feasible.** Recommended design:
    flat repo on the `gh-pages` branch (`dpkg-scanpackages --multiversion`
    + `apt-ftparchive release` + GPG InRelease, deployed via
    peaceiris/actions-gh-pages) — recipe proven by davidboulay/Clippy and
    K0IN/apt-github-pages. Pool-layout alternative via reprepro/aptly
    (production: atsign-foundation/noports-apt). Releases-hosted flat repo
    documented as fallback (production: mieweb/opensource-server,
    NeverWrite, OpenList). Pages limits (1 GB site, 100 GB/mo soft
    bandwidth) do not bite at our package scale. The three actions cited
    in older blog posts (burneracct/deb-action, sarusso/tinydeb,
    drom92/debian-repo) are all deleted — tooling list updated to
    currently maintained options.
  - Open decisions recorded: FPGA-stack redistribution review, dedicated
    ed25519 signing key custody, tag naming/push propagation, apt layout
    choice, CI Debian mirror, QEMU gate placement.

## [2026-08-15] — web888-websdr 2026.730-8 (0020/0021: admin console freeze + garbled echo)

### Fixed
- **Admin console tab froze the browser tab and echoed garbled text**
  (user report 2026-08-14, after the bash fix in 7746e36 made the console
  actually usable): one shared root cause on the wire — mongoose
  `mg_url_encode()` does not percent-encode `%` itself, so any console
  output containing `%` (notably ping's `0% packet loss`, or typing
  `echo 100%`) reached the client with a raw `%`. Client-side
  `decodeURIComponent` then failed; `kiwi_decodeURIComponent()`'s recovery
  loop only set its `double_fail` bail-out when it actually removed a
  `%xx` sequence, so a bare `%` made the `while (obj == null)` loop spin
  forever — 100% CPU, frozen tab. `kiwi_output_msg()`'s catch-fallback
  displayed the raw percent-encoded string, which was the visible garble.
  Reproduced by replaying captured `console_c2w` payloads against the
  stock parser: the first `0%%20` message froze the tab instantly; a
  no-op `kiwi_output_msg` survived everything.
- `config/websdr/patches/0020-encode-percent-in-kiwi-str-encode.patch`:
  expand every raw `%` to `%25` after `mg_url_encode()` in
  `kiwi_str_encode()` (`support/str.cpp`).
- `config/websdr/patches/0021-decodeURIComponent-infinite-loop.patch`:
  track a `removed` flag in `kiwi_decodeURIComponent()`
  (`web/kiwi/kiwi_util.js`) and force `double_fail` when the cleanup pass
  removed nothing — malformed encodings can no longer spin the loop even
  if some other producer leaks a bad payload.
- `config/websdr/patches/0022-console-no-double-decode.patch`
  (`web/kiwi/admin.js`): console output is decoded **twice** on the
  client — `console_c2w` text passes through `kiwi_output_chars()` (decode
  #1) and then `kiwi_output_msg()` (decode #2), so any shell output
  containing `%` (df `43%`, ping `0%`) failed decode #2 even after the
  server-side `%25` fix. Set `no_decode: true` on `admin.console` (the
  same pattern FT8/digi_modes already use) so `kiwi_output_msg()` renders
  the already-decoded text as-is.
- Caveat discovered during rollout: the first revision of 0020 expanded
  *every* `%`, including the `%XX` sequences `mg_url_encode()` emits for
  bytes ≥ 0x80 — double-encoding them and overflowing the `slen*3+1`
  buffer, which crashed `websdr.bin` in a `free(): corrupted unsorted
  chunks` restart loop on device. The shipped 0020 only expands a bare
  `%` (not followed by two hex digits).
- Verified on hardware (chrome-devtools MCP): Connect → prompt, `ls` /
  `pwd` / `df -H` render cleanly including `Use%`/`43%` columns, no
  console freeze, no server crash.
  Deployed as `web888-websdr_2026.730-8_armhf.deb` (same build also
  carries 0151+0152).

## [2026-08-14] — web888-websdr 2026.730-8 (0152: /admin extensions lost on queue overflow)


### Fixed
- **/admin Extensions tab showed only Antenna Switch** (regression
  introduced by 0151 in 2026.730-7, first observed 2026-08-14): routing
  all `send_msg*()` sends through the s2c nbuf queue gave control
  messages the stream-data backpressure policy — `nbuf_allocq()` drops
  silently past `ND_HIWAT=64` and latches `ovfl` until the queue drains
  below `ND_LOWAT=32`. The /admin startup burst (~200 queue entries:
  cfg frames + ~170 `log_msg` + 25 `ext_call` config calls) overflowed
  it and the `ext_call` extension-config batch was silently dropped, so
  only `ant_switch` (Web-888's own extension, which registers its admin
  config independently of the burst) rendered. Nondeterministic per
  page load depending on poll-thread drain rate.
- `config/websdr/cherry-picks/0152-websocket-control-msgs-no-drop.patch`:
  adds `nbuf_allocq_critical()` to `net/nbuf.{h,cpp}` — bypasses the
  `ovfl` latch, drops only past a pathological 1024-entry cap and logs
  loudly (`nbuf: CRIT HIWAT ... exceeded`) — used by
  `send_msg_buf()`/`send_msg_mc()` in `support/misc.cpp`. Audio/WF
  stream data keeps the original drop-under-backpressure behaviour.
- Verified on hardware: 7/7 /admin reloads render all extension config
  navs (was intermittent before), RX main page waterfall/audio
  streaming unaffected.

## [2026-08-14] — FSBL source-build plan (F1 research complete)

### Added
- `docs/dev/fsbl-source-build-plan.md` — full implementation plan for TODO
  F1 (build the FSBL from source instead of reusing the stock binary),
  compiled from three research passes (local repo/binary analysis, embeddedsw
  toolchain, ps7_init acquisition paths). Key outcomes that refine the
  original F1 assumptions:
  - No Vitis/xsct needed at all: vendor the embeddedsw `xilinx_v2023.1`
    subset (MIT) and use the official from-git build
    (`make BOARD=web888 CC=arm-none-eabi-gcc`); host gcc 16.1.0 is usable.
  - ps7_init acquisition: primary path is signature-based extraction of the
    15 data arrays from `work/stock/fsbl.bin` (hardware-proven ground truth,
    zero approvals); the one-time Vivado 2023.1 pre-synthesis XSA export is
    demoted to an optional provenance pass that must match the extraction.
  - Deliberate behavior delta identified: the stock FSBL predates the hooks'
    GPIO commits, so a source-built FSBL will newly drive MIO49/MIO10 and
    honor the EEPROM `refclock=` override — to be documented when it lands.

## [2026-08-14] — fix /admin websocket frame corruption (0151)

### Fixed
- **0151-kiwi-send-msg-via-s2c-nbuf-queue.patch** fixes the probabilistic
  `/admin` websocket disconnects root-caused on 2026-08-13: the three
  `mg_ws_send()` leaves in `support/misc.cpp` (`send_msg_buf()`,
  `send_msg_mc()`, `snd_send_msg_encoded()`) now enqueue onto the
  connection's s2c nbuf queue instead of touching `c->send` directly, so
  only the web_server task's MG_EV_POLL flush writes/consume the mongoose
  send buffer. This restores the cross-thread serialization that 0144 lost
  together with mongoose's `mongoose_lock`, without patching the vendored
  mongoose 7.14 amalgam.
- Built as `web888-websdr 2026.730-7` and deployed to hardware. Verified:
  `scripts/test-websocket-frames.py` 4 × 60 s runs with zero frame
  violations (pre-fix: 2 of 6 runs corrupted within seconds), two
  concurrent `/admin` browser tabs through a several-minute soak incl.
  Log/Console tab clicks with zero websocket console errors, and zero
  `mg_error` lines in the server journal.
- Docs: KNOWN-ISSUES §6 marked FIXED; investigation doc
  `mongoose-websocket-frame-corruption-investigation.md` updated with the
  fix and verification results; TODO item closed.

## [2026-08-13] — root cause identified: /admin websocket frame corruption

Investigation only — no code fix yet. The probabilistic `/admin` websocket
disconnects (page dies right after open or on button clicks, all browsers)
are caused by cherry-pick 0144 deleting mongoose's global `mongoose_lock`:
`send_msg*()` from non-webserver threads now races the web task's poll
flush and emits malformed frames; the browser kills the connection
(protocol error), producing the server-side `socket error 2` +
`ADMIN connection closed` symptom.

### Added

- **`docs/dev/mongoose-websocket-frame-corruption-investigation.md`** —
  full root-cause writeup (wire evidence, code-level race analysis,
  deployment timeline, fix directions).
- **`scripts/test-websocket-frames.py`** — concurrent-connection frame
  validator / corruption reproducer (exit 1 on malformed frames).
- **KNOWN-ISSUES §6** — the defect; **TODO** fix item under KiwiSDR
  upstream alignment.

### Changed

- **`docs/dev/mongoose-websocket-socket-error-investigation.md`** (0148
  investigation) — status amended: the `socket error 2` drop is a
  downstream symptom of the frame corruption, not an independent issue;
  0148 remains a close/logging fix only.
- **KNOWN-ISSUES §4 watchlist** — 0148 bullet reworded accordingly.

## [2026-08-13] — fix web admin console tab on Debian

The admin page Console tab (browser terminal) was completely broken on
Debian, and several of its shortcut buttons relied on stock-firmware or
missing tooling.

### Fixed

- **Console tab: `/bin/sh: 0: Illegal option --` on connect** —
  `ui/admin.cpp` spawned the console shell as `/bin/sh --login`; on Debian
  `/bin/sh` is dash, which rejects the GNU-style long option and exits
  immediately. New Debian patch
  `config/websdr/patches/0018-admin-console-bash.patch` changes the spawn
  to `/bin/bash --login` (bash is in the base system), appended to
  `config/websdr/debian-patches-series`.
- **"enable hotspot" console button pointed at stock-only
  `/root/wifi/hotspot.sh`** — new patch
  `config/websdr/patches/0019-admin-console-buttons-debian.patch` guards
  the command with `test -x` and prints "hotspot.sh not present on
  Debian" instead of a shell "not found" error. The hotspot feature
  itself remains stock-only; Debian WiFi uses standard tooling.
- **Console button commands missing in the image** — `htop`, `tmux`,
  `curl`, `rsync` and `bash-completion` added to the rootfs package set
  in `scripts/configure-rootfs.sh` so the console tab's `htop`/`tmux`
  buttons (and general console use) work out of the box.
- User docs: new "Admin console tab" subsection in
  `docs/user/usage.md` (features, tmux 80×24 window-size note, hotspot
  button behaviour on Debian).

## [2026-08-12] — project review follow-up: doc/data/packaging/script fixes

Defects surfaced by the 2026-08-12 whole-project review. Each is a
one-spot factual/consistency fix with no behaviour change.

### Fixed

- **F16: `debian-kernel-options-research.md` status updated to reflect the
  implemented decision** — the doc still read "Status: research only — no
  execution" and its pre-execution checklist was left unchecked, but Option 2
  (own kernel .deb on Debian's 6.12 source + Debian config) is the default
  kernel build chain (`scripts/build-kernel-6.12.sh`,
  `config/kernel-web888-6.12.fragment`, TODO step 6). Status now says
  "decision implemented"; the checklist is checked off with pointers to the
  real artifacts; the §7 "Now: Option 3" recommendation is noted as
  superseded (Option 2 was taken directly).

- **F15: Chinese option labels translated in `debian-kernel-options-research.md`** —
  the doc mixed untranslated `方案一/二/三` (Option 1/2/3) into an otherwise
  English corpus, and those labels are referenced throughout §6–§8. All
  occurrences (including a stray standalone `三` in `Option 2/三`) now read
  `Option 1/2/3`; the file is fully English.

- **F10: `quick-reference.md` LED section reconciled with hardware-facts.md** —
  the table claimed D0 "OFF = System not booted" and D2 "flashes with web
  activity", both misleading on the Debian image (D0 is OFF normally until
  a bitstream is loaded; D2 is a boot/heartbeat indicator, not a web
  indicator). Reworded to match the authoritative `hardware-facts.md`:
  D2 lights briefly then off within ~1 s once the kernel boots (stays on =
  early-boot stall); D0 steady ON only after a bitstream loads (off is
  normal early / on non-stock OS); added D3 and the `prog_done` sysfs check
  as the authoritative FPGA-load indicator.

- **F9: broken source path fixed in mongoose investigation doc** —
  `docs/dev/mongoose-websocket-socket-error-investigation.md` cited the
  SO_ERROR precedent as `pkgs/sdrp_server/sdrp_server.cpp`; the real path
  (and the spelling used in the cherry-picks manifest) is
  `pkgs/sdrpp_server/sdrpp_server.cpp` (double p). Both occurrences
  corrected.

- **F8: retracted "D8 LED" claim removed from `zynqsdr-port-notes.md`** —
  the note said "D8 (FPGA-loaded LED) stays off until userspace loads a
  bitstream", but `docs/research/hardware-facts.md` explicitly retracts
  this ("There is NO 'D8' — earlier session notes referencing D8 were a
  naming error"). Reworded to state `prog_done=0` until userspace loads a
  bitstream, with no LED reference.

- **F7: GPIO bank corrected EMIO→MIO in two Red Pitaya dev docs** —
  `docs/dev/redpitaya-upstream-delta.md` and
  `docs/dev/redpitaya-websdr-coexistence.md` described the PE4312 DSA
  bit-bang pins as "EMIO 11/13/12 (sysfs 523/525/524, base 512)", but
  base 512 + 11/13/12 are **MIO** pins (per the authoritative
  `docs/research/hardware-facts.md`); EMIO 11/13/12 would be sysfs
  577/578/579. Now reads MIO, matching both hardware-facts.md and the
  coexistence doc's own §6 resolution.

- **F14: `pipefail` added to two bash verify/test scripts** —
  `scripts/qemu-verify-step4.sh` and `scripts/test-redpitaya-mode.sh` used
  bare `set -u`; upgraded to `set -uo pipefail` so a failing command inside
  one of their piped checks can no longer be swallowed. The third script
  flagged in the review, `scripts/capture-hw-state.sh`, is `#!/bin/sh`
  (dash, no `pipefail` support) and has no local pipelines — its only pipes
  are inside the remote SSH command strings — so it is intentionally left
  unchanged.

- **F12: `License:` field added to both Debian source control files** —
  `packaging/web888-websdr/debian/control` and
  `packaging/web888-redpitaya/debian/control` declared
  `Standards-Version: 4.6.2` but carried no `License:` field. Added
  `License: GPL-2.0+` (websdr, matching the project declaration) and
  `License: MIT` (redpitaya, its documented upstream license).

- **F11: `web888-redpitaya` changelog StartLimit values corrected** — the
  changelog entry still read `StartLimitIntervalSec=60 StartLimitBurst=5`
  while the shipped `web888-rpapp@.service` carries the later-tuned
  `120`/`10` (the unit's own comment documents the 10/120 reasoning).
  Changelog now matches the unit.

- **F5: `cherry-picks.manifest` 0114 slot reconciled with the on-disk patch** —
  the slot was still `pending 0114-kiwi-kiwi-nonemptystr.patch` while the
  quilt series actually applies `0114-kiwi-str-helpers.patch`, which
  consolidates the three Batch-B str-helper ports (0114
  `kiwi_nonEmptyStr`/`kiwi_nonEmptyStrRemNL`, 0115 `kiwi_str_ASCII_static`
  len param, 0116 `kiwi_fmt_usec`). 0114 is now `applied` with all three
  Kiwi commits; 0115/0116 marked merged-into-0114. The manifest now matches
  the series and the on-disk file count.

## [2026-08-12] — websdr: antenna-switch SNR re-measure (patch 0150)

### Added

- **0150: SNR re-measurement on antenna change** — restores the
  ant_switch↔rx_snr coupling 0149 had dropped (on the wrong assumption
  that the fork had no ant_switch support). A server-side hook in
  `ant_switch_setantenna()`/`ant_switch_toggleantenna()` immediately
  re-wakes the SNR measurement task after an antenna change when the
  admin checkbox "Measure on antenna change" (`snr_meas_ant_sw`) is
  enabled — adapted from upstream's client-side `SET antsw_snr` (5 s
  delayed wake; the fork's scheduler has no delayed re-wake primitive).
  Deb 2026.730-6.

### Rejected

- **Upstream SNR-gated default antenna selection** — evaluated and not
  ported: requires re-platforming upstream's pluggable ant_switch backend
  framework for a public-multi-antenna-site feature (idle default antenna
  / ground-when-idle). Rationale recorded in
  `config/websdr/cherry-picks/PROVENANCE.md` (0150 section).

## [2026-08-12] — websdr: 0147 patch refresh (dpkg-source fuzz-0 build fix)

### Fixed

- **0147 FaxDecoder.cpp section regenerated with exact context** — the
  original hand-applied hunk #2 only applied with fuzz 2, which plain
  `patch --dry-run` tolerates but `dpkg-source` (`patch -F 0`) rejects,
  breaking the deb build at the 0147 step. The section was regenerated
  from a reconstructed post-0146 series tree; 0147/0148/0149 all verified
  with `patch -p1 --dry-run -F 0` on their respective bases.

## [2026-08-11] — websdr: KiwiSDR rx_snr SNR framework port (cherry-pick 0149)

### Added

- **Cherry-pick 0149: port KiwiSDR's `rx_snr` SNR measurement framework**
  (plan doc step B.4). `rx/rx_snr.{h,cpp}` imported wholesale and adapted
  to Web-888's scheduler (TaskSleepSec/TaskWakeupF instead of coroutine
  deadline flags Web-888 lacks), globals (`freq_offset_kHz`,
  `MAX_ZOOM` ≡ upstream `ZOOM_CAP`, moved to `rx_waterfall.h`), and missing
  helpers (`cfg_true`/`cfg_int_` local macros). Old hourly-only SNR block
  removed from `rx/rx_util.{h,cpp}`. Gains vs the old code: VDSL
  strong-signal run filter (`snr_filter_*` cfg), minute-granularity and
  fully custom measurement intervals (`snr_meas_custom_min`), custom band
  definition, ham-band and AM-broadcast-band measurements (gated by
  `snr_meas_ham`), `/snr` JSON now reports `imin`/`ant` and float band
  edges, and the admin **"Measure SNR now"** button finally triggers an
  on-demand measurement server-side (`SET snr_meas` →
  `TaskWakeupF(SNR_meas_tid)`; previously a UI no-op). New local
  `snd_send_msg()` with `SM_SND_ADM_ALL` (upstream port) pushes
  `snr_stats` spinner feedback to live admin pages. `web/kiwi/admin.js`
  gains the full v1.902 SNR options UI (9-entry interval select, custom
  interval/band inputs, measuring spinner). KiwiSDR's
  `snr_meas_ant_sw`/ant-switch integration deliberately skipped — Web-888's
  ant_switch extension has no SNR coupling. New patch
  `config/websdr/cherry-picks/0149-kiwi-rx-snr-port.patch`; deb
  `web888-websdr 2026.730-5`.

## [2026-08-11] — websdr: mongoose EPOLLERR graceful-close fix (0148)

### Fixed

- **Cherry-pick 0148 (Web-888 local): `/admin` websocket `socket error 2`
  drops.** epoll `EPOLLERR` in mongoose's `mg_iotest()` also fires on a
  graceful peer close (admin browser navigating away), sending the
  connection down the `mg_error` hard-close path and logging an error
  ~0.5 s after every connect. The epoll branch now reads `SO_ERROR` via
  `getsockopt()` first (`sdrpp_server` precedent): only real pending
  socket errors hard-close; graceful closes shut down quietly through the
  normal read path. New patch
  `config/websdr/cherry-picks/0148-mongoose-epollerr-graceful-close.patch`;
  background in
  `docs/dev/mongoose-websocket-socket-error-investigation.md` (now
  tracked). Deb `web888-websdr 2026.730-4`.

## [2026-08-11] — websdr: FAX recording info-leak fix (cherry-pick 0147)

### Fixed

- **Cherry-pick 0147: KiwiSDR `f98b3779` (post-v1.902) — remove the FAX
  extension's server-side recording.** Every FAX received by any user was
  written to a fixed, world-downloadable file `/root/samples/fax.chN.pgm`
  that anyone could fetch afterwards, leaking other users' receptions.
  Recording is replaced by a browser-side **Save** button exporting the
  displayed canvas as a timestamped JPEG download (like the other
  extensions). New patch
  `config/websdr/cherry-picks/0147-kiwi-fax-recording-info-leak.patch`
  (registered in the series, manifest, and PROVENANCE); deb
  `web888-websdr 2026.730-3`.

## [2026-08-11] — build-all.sh defaults to the U-Boot chain

### Changed

- **`scripts/build-all.sh` defaults to the U-Boot boot chain.** New
  `CHAIN=uboot|stub` knob (default `uboot` = stock FSBL + full U-Boot as
  SSBL — now the production chain); `CHAIN=stub` keeps the legacy
  stub-SSBL chain buildable as rollback (pairs with `KERNEL=6.6` for the
  full linux-xlnx 6.6 rollback). When `CHAIN=uboot`, the pipeline runs
  `scripts/build-uboot.sh` as step 8g and emits
  `output/web888-debian-uboot.img`; `stub` keeps the previous
  `final` behaviour. The run banner prints the selected chain and kernel.

### Added

- **`scripts/test-qemu.sh` `uboot` mode** — boots
  `output/web888-debian-uboot.img` through the real boot flow: QEMU
  direct-boots the U-Boot ELF (FSBL not emulated), U-Boot finds and runs
  `boot.scr` from the image FAT, which loads zImage+dtb and boots Linux
  from the ext4 rootfs. Gate = login prompt on the serial log. No ssh
  hostfwd in this mode (eth0 still cannot probe under QEMU — phy@1
  mismatch, and no 24c64 for the MAC).
- **`docs/user/building.md`** — user documentation for the build system:
  the two boot chains, every configurable knob of `build-all.sh`
  (`KERNEL`, `CHAIN`, `DEBIAN_MIRROR`) and of the per-step scripts
  (`DEBIAN_SECURITY_MIRROR`, `GOVERNOR`, `KIWI_TREE`), the manual per-chain
  build commands, QEMU gate usage including the known QEMU-vs-hardware
  differences, and the produced artifacts. Linked from the docs/user
  index, README.md, README.zh-CN.md, and docs/user/flashing.md.

### Verified on hardware

- Flashed `output/web888-debian-uboot.img` to SD and booted the board:
  the full chain (stock FSBL → full U-Boot SSBL → boot.scr → 6.12
  kernel) comes up; `eth0` and the kernel fdt `local-mac-address` carry
  the factory MAC (`ce:cf:3f:f6:d5:1b`); the DHCP lease is stable across
  a controlled reboot (same IP); `web888-websdr.service` starts, the
  FPGA bitstream loads (zynqsdr control+data plane), and the OpenWebRX
  UI answers HTTP 200 on `:8073`; zero journal errors on both boots.

## [2026-08-10] — U-Boot plants the factory MAC from the board EEPROM

### Added

- **U-Boot reads the per-unit MAC from the board EEPROM and sets
  `ethaddr` before ethernet probes** (`config/u-boot/0002-board-eeprom-mac.patch`,
  `CONFIG_WEB888_EEPROM_MAC`). The MAC is stored raw at offset 0x10 of the
  24c64 EEPROM on i2c0 (chip 0x50). Previously the GEM fell back to
  `CONFIG_NET_RANDOM_ETHADDR`, U-Boot's `fdt_fixup_ethernet` injected that
  random MAC into the kernel fdt as `local-mac-address`, and the board
  re-IPed on every boot. An `ethaddr` already in the environment (uEnv.txt
  operator override) still wins. Verified on hardware: eth0 and the kernel
  fdt `local-mac-address` are the factory MAC (`ce:cf:3f:*`) across reboots.
- **Register-level EEPROM read in board code, bypassing the cdns i2c
  driver** — the Zynq i2c0 controller is the r1p10 core with the
  BROKEN_HOLD_BIT erratum (compatible `cdns,i2c-r1p10`): the driver's
  multi-message read (offset write + 6-byte read) wedges with the HOLD bit
  stuck and times out with no RXDV, while 1-byte reads complete. The
  board code instead bit-bangs the controller registers directly: a 2-byte
  offset write with STOP (the 24c64 address counter survives STOP), then a
  plain current-address read — no HOLD, no repeated start. Probing the i2c0
  bus device first initializes the controller (clock divisors); bus state
  varies boot-to-boot, so the read retries 5× with 50 ms backoff.
- `config/u-boot/zynq-web888.dts` — `u-boot,i2c-offset-len = <2>` on the
  eeprom node (24c64 needs 2-byte addressing; needed if anything binds the
  i2c_eeprom driver in U-Boot).

## [2026-08-08] — Research: stock FSBL is source-rebuildable (new TODO F1)

### Added

- `docs/dev/TODO.md` — new "Source-built FSBL" work item (F1): replace the
  reused stock FSBL binary with one built from source. Feasibility confirmed
  against the pinned RaspSDR/red-pitaya-notes fork (`work/redpitaya-src`):
  the FSBL is the Xilinx `zynq_fsbl` template generated by HSI
  (`scripts/fsbl.tcl`), the Web-888 PS7 config is the Red Pitaya board
  preset `cfg/red_pitaya.xml` (68 lines; DDR = MT41J256M16 16-bit = 512 MB,
  matching both vendor boot chains' identical FSBL binary), and the Si5351
  122.88 MHz / EEPROM-MAC / `refclock=` hooks are `patches/
  red_pitaya_fsbl_hooks.c` + `patches/fsbl.patch`. The only missing source
  artifact is Vivado-generated `ps7_init.c/h` — a one-time HSI run (XSA
  export only, no bitstream synthesis) sharing the U3 Vivado install, after
  which per-release rebuilds need only `arm-none-eabi-gcc`.

## [2026-08-07] — Hardware gates on the 6.12 chain: smoke, E2E, RP round-trip, reboot-loop

Ran the outstanding hardware gates against the dev unit on the
`6.12.100-web888` kernel (see `docs/dev/TODO.md`).

### Added

- `scripts/hw-test/ws-e2e.py` — host-side websdr websocket E2E probe
  (no dependencies). Handles three fork protocol quirks verified against
  `work/websdr-src`: MSG frames arrive with the *binary* opcode; SND rx
  params are only accepted after `MSG audio_init`; the client must send
  `SET keepalive` every ~5 s and `SET AR OK in=… out=…` to complete
  `CMD_ALL` (`CMD_FREQ|CMD_MODE|CMD_PASSBAND|CMD_AGC|CMD_AR_OK`) or the
  server kicks the connection (`rx_sound.cpp`, `rx_sound_cmd.h`).
  Asserts real audio (`SND`) and waterfall (`W/F`) binary frames.
- `scripts/hw-test/hw-roundtrip.sh` — RP-coexistence gate (P4.5): 10×
  `web888-mode` round-trips websdr↔RF-active RP app with :8073 recovery
  polls, reboot-default check, 1 h soak, final `ws-e2e.py`.
- `scripts/hw-test/hw-reboot-loop.sh` — WebSDR deeper gate: reboot ×3
  verifying websdr self-heals as the `web888` user after every boot,
  then a multi-hour soak with journal error scans and a final E2E.
- `scripts/hw-test/mmap-test.c` — per-region `/dev/mem` mmap probe used
  to rule out STRICT_DEVMEM as the hpsdr SEGV cause.
- `scripts/hw-test/README.md` documents the new tools and warns the
  gates reboot the device (never run two concurrently).

### Fixed

- **hpsdr SEGV on the dev unit — stale deb, not a code bug.** The
  round-trip gate caught `sdr_receiver_hpsdr-server` segfaulting at
  start (fault address 0). Root cause: the unit still ran
  web888-redpitaya **2025.430-1** (unpatched vendor peri.c — sysfs GPIO
  EBUSY → NULL `FILE*` deref); the fix had been built as **2025.430-2**
  the day before but never deployed. Deployed it; hpsdr now starts
  (`attenuator initialize succeed (zynqsdr ioctl)`), UDP :1024
  discovery live, and the full gate passed (`ROUNDTRIP_OK`: 10/10
  iterations, reboot-default correct, 1 h soak clean, final E2E OK).

### Verified (hardware)

- `zynqsdr-smoke hw` → `ZYNQSDR_SMOKE_OK` on 6.12 (15-ioctl ABI,
  signature `0xaa55020c` = 12 RX + 2 WF, DNA, GPIO readback `0x155`).
- `ws-e2e.py` → `E2E_OK`: real audio + waterfall frames; service runs
  as `web888` with XDG paths under `/var/lib/web888`; zero self-update
  attempts in the journal.
- Reboot-loop ×3 + 2 h soak → `REBOOTLOOP_OK`: websdr healthy ~65 s
  after every boot (3/3), 24/24 soak checks clean (zero error-level
  journal lines), final `ws-e2e.py` E2E OK. (Gate logs in `.tmp/` on
  the build host; result recorded in `TODO.md`.)
- Scrubbed the dev unit's LAN IP from tracked files; hw-test gates now
  default to `DEVICE=web888.local`.

## [2026-08-07] — Waterfall engine (BUG 3): known-issue entry retired

Operator-verified the waterfall engine fix is clean at all zooms on the
dev unit, including z7 (the regime that originally exhibited the
16-frame-period comb+stripe artifact — see
[`docs/research/zynqsdr-port-notes.md` §14](../research/zynqsdr-port-notes.md)
for the full root cause and the three-place fix). The §2 entry's
"two cosmetic leftovers" were both non-defects: the regime A→B
transition is moot post-fix, and the stock-firmware A/B capture is a
reference wishlist item rather than an open defect.

### Removed

- `KNOWN-ISSUES.md` former §2 (Waterfall engine — BUG 3) — fully
  resolved and hardware-verified. Per the file's intro policy, resolved
  items are removed from the file; section numbers are stable so
  historical references (e.g. `CHANGELOG.md` 2026-08-06 doc-scrub entry
  referencing §2) may point at removed entries by design.
- The fix itself is preserved as the canonical reference in
  `docs/research/zynqsdr-port-notes.md` §14, and the three code changes
  remain in place: `config/kernel/zynqsdr.c` WF_PARAM reset pulse,
  `config/websdr/patches/0012-wf-engine-decim-rearm.patch`, and the
  `rx_waterfall.cpp` non-shared non-overlapped param+rearm logic.

## [2026-08-06] — README: clarify that this is a software-only project on stock Web-888 hardware

### Changed

- `README.md` and `README.zh-CN.md`: added a prominent callout right
  under the title explicitly stating that this is a 100% software
  project running on the existing, stock Web-888 (Zynq-7010) SDR
  receiver exactly as shipped by the manufacturer — no new hardware is
  involved, only the TF card contents change. Addresses a recurring
  misconception that this project designs or builds new hardware.

## [2026-08-06] — README: add user-facing Highlights section

### Added

- New `## Highlights` section in both `README.md` and `README.zh-CN.md`
  (inserted between the AI-vibe-coding notice and the `## Why` section).
  Six bullets summarise the user-visible value proposition (Debian
  default kernel/firmware → Wi‑Fi dongle support, ext4 TF root partition
  sized by the card, KiwiSDR backports, low-memory/flash tuning
  including zram and log2ram, WebSDR running as a dedicated non‑root
  user under systemd, WebSDR + Red Pitaya coexistence in one image) in
  user-friendly language. Existing `## Why` and `## What works today`
  sections are preserved unchanged — they answer different questions
  (rationale and technical status respectively).

## [2026-08-06] — GPS verified end-to-end; known-issue entry retired

Operator-verified the full GPS chain on the dev unit: satellite fix →
gpsd SKY/TPV → chrony GPS+PPS refclocks → WebSDR-admin GPS page, all
working (see the 2026-08-06 GPS entry below for the root cause and fix).

### Removed

- `KNOWN-ISSUES.md` former §1 (GPS: gpsd switching the ATGM336H to
  UBX-only) — resolved and hardware-verified. The file's intro now states
  the policy: resolved items are removed from the file, and section
  numbers are kept stable so historical references make sense.
- `TODO.md` "GPS recovery" section — all items done and verified.

### Changed

- Stray references to the removed known-issue entry repointed to this
  changelog (`docs/user/troubleshooting.md` §5, `docs/user/usage.md` GPS
  section, `scripts/configure-rootfs.sh` comments).

## [2026-08-06] — mDNS device discovery (avahi on the Debian image)

### Added

- `configure-rootfs.sh`: install `avahi-daemon` + `libnss-mdns` and enable
  `avahi-daemon.service`/`.socket`. The device now advertises itself as
  `web888.local` (hostname-based, IPv4 + IPv6) and resolves other
  `*.local` hosts via `mdns4_minimal` (libnss-mdns' postinst wires it
  into `/etc/nsswitch.conf`; listed explicitly because the build uses
  `--no-install-recommends`). RAM cost is a few MB.
- Hardware-verified on the dev unit: host-side
  `avahi-resolve-host-name web888.local` returns the unit's IPv6 and
  IPv4 addresses, and mDNS resolution survives a reboot.
  `docs/dev/TODO.md` "Networking / discovery" item closed.
- Note: this changes the image build for *future* flashes only — existing
  installs get the same result with
  `apt-get install avahi-daemon libnss-mdns`.

### Changed

- Discovery docs updated everywhere (`AGENTS.md`, `docs/user/flashing.md`
  §3, `usage.md`, `quick-reference.md`, `troubleshooting.md` §1,
  `docs/research/hardware-facts.md` §Discovery): `web888.local` mDNS is
  now the primary discovery path; MAC-prefix scanning (`ce:cf:3f:*`)
  documented as the fallback.

## [2026-08-06] — GPS: fix gpsd poisoning the ATGM336H into UBX-only mode

Root-caused the long-standing "no GPS data anywhere" defect
(`KNOWN-ISSUES.md` §1) on hardware: Debian gpsd 3.25's u-blox driver
rewrites the chip's message config on connect (NMEA off, UBX NAV on), and
the ATGM336H's battery-backed RAM keeps that config across reboots — so
every boot after the first gpsd connect found the chip in UBX-only mode,
with no NMEA and (because gpsd enables no SVINFO substitute on this chip)
no satellite/skyview data for the WebSDR admin page either.

### Fixed

- `configure-rootfs.sh`: `GPSD_OPTIONS` gains `-b` (read-only) so gpsd
  never writes chip config. Verified on hardware: NMEA output now survives
  gpsd restarts. Existing installs need the same one-line edit in
  `/etc/default/gpsd`.

### Added

- `scripts/hw-test/atgm336h-fix.py` — dependency-free on-device tool for
  the ATGM336H: classify the NMEA/UBX port mix (`status`), restore 1 Hz
  NMEA (`enable-nmea`), return to factory pure-NMEA (`disable-ubx`),
  cold-start the GNSS engine (`cold-start`), optional flash save (`save`),
  or the full sequence (`fix`). Used to repair the dev unit's chip.

### Changed

- `KNOWN-ISSUES.md` §1 rewritten: confirmed root cause, deployed fix, and
  the two gpsd quirks that hid all satellite data (no SVINFO substitute;
  the SiRF-hairball check discards GSV with all-zero azimuths, which is
  the chip's state until its first fix). Remaining verification step is
  antenna/sky-view dependent and assigned to the operator (`TODO.md`).
- `docs/user/troubleshooting.md` §5 and `docs/user/usage.md` GPS section
  updated: UBX-only limitation replaced by the fix + the one-line remedy
  for pre-2026-08-06 images; document that the satellite list stays empty
  until the first fix.

## [2026-08-06] — Published to GitHub

The cleaned single-commit `master` is now public at
<https://github.com/SteamedFish/web888-debian>. The pre-cleanup history
stays on the forgejo-only `master-pre-cleanup` archive branch.

## [2026-08-06] — Drop one-off SIGILL observation

### Removed

- The `ls`/`find` SIGILL entry (`docs/research/hardware-facts.md` and
  `docs/user/troubleshooting.md` §9): observed exactly once on an early
  image, never reproduced on any later image — not a real issue.

## [2026-08-06] — De-personalise contributor-facing docs; comment code scrub

Comment/doc-only changes; no runtime or code logic changed.

### Removed

- Personal maintainer workflow rules from `AGENTS.md` that would bind other
  contributors' tooling: the no-worktrees policy, the GPG-signing
  requirement, the merge policy, and the private remote URL.
- Arch-Linux/distrobox host specifics (`AGENTS.md`, `scripts/env-setup.sh`,
  `scripts/hw-test/README.md`) — the toolchain check is host-neutral now.
- Dangling internal milestone codes from code/config/packaging comments
  (`M1`–`M6`, `M4a`, `P0.1`–`P4.5`, `D2`–`D8`) whose plan documents no
  longer exist, and the undocumented `BUG 2` label (`BUG 3` stays — it is
  documented in `docs/research/zynqsdr-port-notes.md` §14 and
  `KNOWN-ISSUES.md` §2). Technical content of the comments unchanged.

### Changed

- `hw-probe.{c,py,armhf}` moved from `scripts/` into `scripts/hw-test/`
  alongside the other on-device diagnostic tools;
  `scripts/capture-hw-state.sh` and the hw-test README updated.
- Device-access ssh note reworded from host-specific to conditional
  ("pass `-p 22` explicitly if the client's ssh config defaults Port…").
- `docs/dev/TODO.md`: added avahi/mDNS device discovery as an open item.

## [2026-08-06] — Post-release stale-content cleanup

Removed stale and misleading references that pointed at abandoned or
retracted work. No runtime or code logic changed (comments and docs only).

### Removed

- References to the abandoned Armbian boot attempt (the armbian image
  never booted on hardware); `AGENTS.md` no longer mentions the
  `~/work/web888-armbian/` read-only repo.
- Documentation and comments describing the retracted SD-CID-derived
  `web888-set-mac` MAC-override rule as if it were current; the EEPROM MAC
  is now described plainly. The self-cleanup `rm -f` that purges stale
  artifacts from a reused `work/rootfs/` is kept unchanged.
- Dangling references to deleted internal plan documents (`plan D1`–`D8`,
  `step2-zynqsdr-driver.md`, `step3-websdr-debian-fixes.md`, the step-4
  plan) across `docs/`, `scripts/`, `config/`, and `packaging/`.
- One dangling internal commit hash (`bb6dc37`) in
  `scripts/install-kernel-deb.sh`.

### Changed

- Resolved-outcome wording where a decision was recorded as still pending:
  `cma.c` not ported (zynqsdr-port-notes), selector UI cut for v1, RP apps
  run as root systemd units (coexistence doc), netfilter acceptance
  checklist completed (debian-kernel-options-research).
- `docs/dev/README.md`: `armbian-optimizations.md` is now described as the
  rationale for the tuning shipped in `configure-rootfs.sh` (it previously
  said "future tuning").

## [2026-08-06] — First public release

The repository was reorganised for public release. No runtime behaviour
changed; this entry records the structural changes only.

### Added

- New user docs: `docs/user/flashing.md` (build/QEMU-gate/flash/first-boot/
  rollback) and `docs/user/usage.md` (services, `web888-mode` switching,
  updates, backup). Section index READMEs for all three doc sections.
- `docs/dev/KNOWN-ISSUES.md` (GPS UBX-only root cause, BUG 3 leftovers,
  watchlist, QEMU limitations).

### Changed

- Documentation reorganised into three sections: `docs/research/`
  (reverse-engineering facts about the stock device), `docs/dev/`
  (development docs: TODO, KNOWN-ISSUES, this changelog, design/SOP
  docs), `docs/user/` (user docs: flashing, usage, quick reference,
  troubleshooting).
- README rewritten as a user-facing introduction (with the "100%
  AI-generated (Kimi K3) vibe coding" notice); AGENTS.md updated
  with the new layout and the mandatory-changelog rule.
- `quick-reference.md` and `troubleshooting.md` adapted to the Debian
  system (stock-firmware procedures quarantined).
- `armbian-optimizations.md` translated to English.
- Debian package maintainer identity unified to
  `SteamedFish <steamedfish@hotmail.com>` across `web888-websdr`,
  `web888-redpitaya`, and the kernel package build
  (`scripts/build-kernel-6.12.sh`).

### Removed

- Agent plan/session directories (`.sisyphus/`, `.zcode/`) and the
  historical process narrative (old TODO/CHANGELOG, completed-plan
  documents, boot-test log) from the public tree — preserved on the
  pre-cleanup archive branch.
- `docs/raw/` primary-source reports; their unique evidence was folded
  into `zynqsdr-port-notes.md` (new Appendix A),
  `stock-kernel-analysis.md`, `security-analysis.md`, and
  `docs/dev/KNOWN-ISSUES.md`.
- Private/environment-specific details from docs and code comments
  (device MAC/IP instances, hardcoded device-IP defaults in deploy/hw-gate
  scripts, host paths, session/date narratives, dangling pre-cleanup
  commit hashes and `.sisyphus` plan references).

For the implemented feature set as of this release, see
[`TODO.md`](TODO.md) § Completed feature set.
