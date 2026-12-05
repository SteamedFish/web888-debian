# Mongoose 7.14 → 7.24 upgrade — assessment and handoff

Date: 2026-12-05. **Status: implemented on branch (7.24 port built, deployed
and runtime-tested on hardware); pending operator hardware sign-off before the
public GitHub mirror.**

The implementation record at the end (§10) lists the deviations from this
assessment that the real 7.24 sources required.
Audience: the follow-up task that will perform the upgrade.

This document records why the upgrade is wanted, how mongoose is wired into the
Web-888 tree today, what a 7.24 port actually collides with, and a step-by-step
plan with tests and rollback. All facts below were verified against the pinned
sources and the upstream tags on 2026-12-05.

## 1. Why upgrade

Mongoose 7.14 is what KiwiSDR vendored; 7.24 is the current upstream release
(tag commit `91b87a6bd8568f101680d4fc0db3d8773f74eb6c`, 2026-11-18). The
releases in between carry security fixes relevant to a public WebSDR:

| Release | Fix | Applies to us? |
|---|---|---|
| 7.15 | `CVE-2024-42383..42392` improved TLS handling | **Only if `use_ssl=true`** (built-in TLS is compiled because CMake defines `USE_SSL`, but the HTTP server defaults to plaintext; outbound HTTPS uses libcurl, not mongoose) |
| 7.18 | `CVE-2025-51495` WebSocket frame offset validation | **Yes** — public WebSocket on :8073 |
| 7.20 | `CVE-2025-65502` OpenSSL low-memory crash | No — we use `MG_TLS_BUILTIN`, not OpenSSL |
| 7.21 | `CVE-2026-37635` JSON float parsing; built-in TLS/mDNS/TCP fixes | JSON/mDNS/TCP not used; TLS only with `use_ssl=true` |
| 7.22 | PPP/NDP OOB reads (`CVE-2026-52054/52068/52070/52073`) | No — `MG_ENABLE_TCPIP=0` on Unix |
| 7.23 | built-in TCP options + TLS X.509 (`CVE-2026-73260/73261/73252/73251/63626`) | TCP no; TLS only with `use_ssl=true` |
| 7.24 | `CVE-2026-106024` WS continuation sequencing, WS masking/length validation, `CVE-2026-141510` HTTP header-table bounds | **Yes** — WS and HTTP parser are on the public path; built-in TCP parts do not apply; TLS only with `use_ssl=true` |

The strongest argument is the WebSocket and HTTP parser surface. The project
does not use `mg_json`, mDNS, PPP, or the built-in TCP/IP stack, and outbound
HTTPS goes through libcurl, so the TLS/TCP CVEs only matter for boards that
enable the optional HTTPS listener (`net.use_ssl`, default false).

## 2. Current integration map

- WebSDR source: `RaspSDR/server` pin `6445a00742e35935a4b2e43453b5a1e3afc7699e`
  (`config/websdr/upstream.pin`).
- The 7.14 vendoring is **not** a separate file: cherry-pick
  `config/websdr/cherry-picks/0144-kiwi-mongoose-7.14-upgrade.patch`
  (29,069 lines, 19 files) rewrites
  `pkgs/mongoose/mongoose.cpp` and `pkgs/mongoose/mongoose.h` in place with the
  7.14 amalgamation plus Kiwi's local hooks.
- Build wiring: `CMakeLists.txt` lines ~410-416 define `KIWI KIWISDR`,
  `MG_ARCH=MG_ARCH_CUSTOM` and `USE_SSL`. `MG_ARCH_CUSTOM` is mandatory:
  without it `mongoose.h` ignores `pkgs/mongoose/mongoose_config.h`.
- `pkgs/mongoose/mongoose_config.h` (12 lines): `MG_ENABLE_IPV6 1`,
  `MG_TLS MG_TLS_BUILTIN` when `USE_SSL`, `MG_ARCH_UNIX`, `MONGOOSE_NEW_API`.
- Local patches that sit on top of 7.14 and **must survive**:
  - `config/websdr/cherry-picks/0148-mongoose-epollerr-graceful-close.patch`
    (epoll `EPOLLERR` + `SO_ERROR` check; upstream 7.24 still has the old
    unconditional `mg_error(c, "socket error")`, so this is still needed).
  - `config/websdr/cherry-picks/0151-websocket-send-via-s2c-queue.patch`
    (`support/misc.cpp`; routes `send_msg*()` through the locked s2c queue).
  - `config/websdr/cherry-picks/0152-websocket-control-msgs-no-drop.patch`
    (`net/nbuf.cpp`, `net/nbuf.h`, `support/misc.cpp`).
  - `0151` remains necessary after 7.24: `mg_ws_send()` still appends the frame
    header and payload with **two separate `mg_send()` calls** and mongoose is
    still single-threaded/documented as such; 7.24 does not restore the 5.6
    `mongoose_lock`.
- 5.6-era compatibility shims live in `web/web.h` / `web/web.cpp`
  (`mg_str_to_cstr`, `mg_http_send_header`, `mg_connection_close`,
  `mg_free_header`, `mg_response_complete`, …). They are called by
  `web/web_server.cpp`, `web/web.cpp`, `rx/rx_server*.cpp`, etc.; they are part
  of the port and must be checked against 7.24, not deleted.
- `web/web_util.cpp:31-35` implements `mg_response_complete()` and sets
  `mc->is_resp = 0;`. **7.24 removes `is_resp` from the public
  `struct mg_connection`** (it becomes HTTP-private), so this line is a known
  compile break and needs a semantic replacement (the flag exists to let the
  Kiwi HTTP shim know a response is still being generated).

## 3. Target and provenance

- Upstream: `cesanta/mongoose` tag `7.24`
  (`91b87a6bd8568f101680d4fc0db3d8773f74eb6c`, 2026-11-18).
- Tarball `https://codeload.github.com/cesanta/mongoose/tar.gz/refs/tags/7.24`
  size 6,170,244 bytes,
  SHA256 `0b21cc2ac2a094600d58f2bd20d42aa21ce88375adefc32af481fe89997285fb`.
- License: `GPL-2.0-only or commercial` (same as the current 7.14 file). Our
  project is GPL-2.0-or-later; the vendored file keeps its own license text.

## 4. Feasibility: 3-way merge

The Kiwi 7.14 file is vanilla 7.14 plus a small local delta (10 hunks in the
implementation, 5 in the header). A three-way merge of
`base = vanilla 7.14`, `ours = current Kiwi 7.14`, `theirs = vanilla 7.24`
produces only **8 `.c` conflicts and 5 `.h` conflicts** — most are context
shifts caused by large upstream insertions (JWT, TLS, LwIP), not semantic
disagreements.

Reproduction (scratch; the existing `work/websdr-src` checkout is at
`6445a00`, already fetched):

```bash
# 1. current post-0144/+0148 files
git -C work/websdr-src worktree add --detach /tmp/mg714 6445a00
cd /tmp/mg714
patch -p1 -f < /path/to/config/websdr/cherry-picks/0144-kiwi-mongoose-7.14-upgrade.patch
#   two unrelated hunks may fail because the Debian patch series is not applied
#   here; only pkgs/mongoose/* matters. Verify:
grep -m1 MG_VERSION pkgs/mongoose/mongoose.h        # 7.14
patch -p1 < /path/to/config/websdr/cherry-picks/0148-mongoose-epollerr-graceful-close.patch
cp pkgs/mongoose/mongoose.cpp /tmp/kiwi714.cpp
cp pkgs/mongoose/mongoose.h   /tmp/kiwi714.h

# 2. vanilla sources
git clone --filter=blob:none --no-checkout https://github.com/cesanta/mongoose /tmp/mongoose
cd /tmp/mongoose
for v in 7.14 7.24; do
  git show $v:mongoose.c > /tmp/v$v.c
  git show $v:mongoose.h > /tmp/v$v.h
done

# 3. merge (ours, base, theirs)
git merge-file -p /tmp/kiwi714.cpp /tmp/v7.14.c /tmp/v7.24.c > /tmp/mongoose-7.24.cpp
git merge-file -p /tmp/kiwi714.h   /tmp/v7.14.h /tmp/v7.24.h > /tmp/mongoose-7.24.h
```

Line numbers below refer to the generated `/tmp/mongoose-7.24.{c,h}` before
resolution; they shift as conflicts are fixed.

### 4.1 Implementation conflicts (8)

| merged line | Theme | Resolution |
|---|---|---|
| 4327 | Kiwi 5.6-compat base64 decode (`dst[j]=src[i]` on invalid input) vs 7.24 strict `dst[0]='\0'; return -1` | Keep the Kiwi branch for `KIWISDR` (Web-888 callers rely on 5.6 behavior), keep upstream strict path under `#else` |
| 5947 | `mg_gdb()` + `mg_log()` vs 7.24 JWT insertion | Keep both: JWT block from 7.24, then Kiwi `mg_gdb`/debug branch in `mg_log` |
| 7247 | Kiwi-private MQTT enum (`MQTT_OK/INCOMPLETE/MALFORMED`, hidden from header because `pkgs/mqtt-c` defines `MQTT_OK`) vs 7.24 `mg_l2_eth_trailer` declaration | Keep both; do not expose the enum in the header |
| 9151 | IPv6 print format: Kiwi prints `x:x:…` (no brackets; `net.cpp::isLocal_if_ip()` compares it) vs 7.24 bracketed `[x:x:…]` | Keep Kiwi `#ifdef KIWISDR` branch; keep upstream `#else` |
| 19577 | socket error label `"socket error 1"` vs TLS CRT-signing block | Keep both |
| 19849 | 0148 `EPOLLERR`/`SO_ERROR` block vs 7.24 TLS ClientHello insertion | Re-apply 0148 to the 7.24 epoll block (see §5.3); keep TLS block |
| 19944 | poll-branch `"socket error 3"` vs TLS encrypted-extensions block | Keep both |
| 20110 | select-branch `"socket error 4"` vs suite of nearby changes | Keep both |

### 4.2 Header conflicts (5)

| merged line | Theme | Resolution |
|---|---|---|
| 587 | RTTHREAD block whitespace/line-ending noise | Take 7.24 (drop Kiwi copy) |
| 2935 | event enum: 7.24 added events/blocks; Kiwi adds `MG_EV_CACHE_INFO`/`MG_EV_CACHE_DONE` | Take 7.24 enum and append the two `#ifdef KIWISDR` members before `MG_EV_USER` (keep the enum tail aligned) |
| 3036 | `struct mg_connection`: 7.24 adds `dscp`, `is_tls_throttled`, `is_bsd` and **removes `is_resp`**; Kiwi adds `init`, `uri`, `query`, `remote_ip`, `local_ip`, `x_real_ip`, `x_fwd_for`, `local_port`, `remote_port`, `te_chunked`, `hm`, `connection_param`, `cache_info` | Take 7.24 struct, append the `#ifdef KIWISDR` block, **do not re-add `is_resp`** |
| 3296 | `struct mg_http_header` vs 7.24 TLS/ECDSA declarations | Keep both |
| 3707 | `#ifndef KIWISDR` MQTT constants + `mg_bin2str` declaration vs a 7.24 insert | Keep both, preserve the `mqtt-c` name-clash guard |

### 4.3 API / struct deltas that matter

- `struct mg_connection`: `is_resp` removed (public). Only
  `web/web_util.cpp:34` writes it; `web/web.h:105` + `web/web.cpp:1366` use the
  shim. Decide the replacement before compiling (e.g. keep a Kiwi-local
  `is_resp` bit in the `#ifdef KIWISDR` block, or drop the flag and rely on the
  shim's own state). This is the only known source break.
- `mg_iobuf_init()`/`mg_iobuf_resize()` changed `int` → `bool`; the Web-888
  code does not call them directly (mongoose internals only).
- `mg_print_ip4/ip6()` use `mg_pfn_t` instead of the spelled-out function
  pointer; `mg_pfn_t` is the same signature, so no call-site change.
- `mg_ws_send`, `mg_ws_upgrade`, `mg_http_reply`, `mg_http_write_chunk`,
  `mg_parse_multipart`, `mg_http_next_multipart`, `mg_url_decode/encode`,
  `mg_http_get_header`, `mg_http_listen`, `mg_mgr_poll`, `mg_send`,
  `mg_printf`, `mg_snprintf`, `mg_vsnprintf` keep their 7.14 signatures.
- 7.24's `mg_ws_send()` still issues two `mg_send()` calls and still has no
  send-path lock → **keep 0151/0152**, do not "simplify" them away.
- 7.24's epoll path still calls `mg_error(c, "socket error")` on `EPOLLERR`
  without checking `SO_ERROR` → **keep 0148** (rebase the hunk).
- Config compatibility probe (2026-12-05): vanilla 7.24 `mongoose.c` compiles
  cleanly as C++ with our exact flags
  (`-DKIWISDR -DMG_ARCH=MG_ARCH_CUSTOM -DUSE_SSL` and the existing
  `mongoose_config.h`) on host g++ (`COMPILE_OK`, 477,768-byte object), so the
  X-macro/config layer (IPv6, built-in TLS, custom arch) is not a blocker; the
  remaining work is the 13 source conflicts and the `is_resp` shim.

## 5. Step-by-step plan

1. **Branch** `mongoose-7.24` from `master`.
2. **Fetch** the 7.24 tarball; record its SHA256 in
   `config/websdr/cherry-picks/PROVENANCE.md` or the new patch header.
3. **Generate** the merged files per §4.
4. **Resolve** the 13 conflicts using §4.1/§4.2; keep every `#ifdef KIWISDR`
   hook. Check `MG_VERSION` is `7.24` and the file still declares
   `SPDX-License-Identifier: GPL-2.0-only or commercial`.
5. **Re-apply 0148** against the merged epoll block. The 7.24 block differs
   slightly (`else if (c->is_readable == 0)`); the SO_ERROR logic from the
   current patch is still correct.
6. **Fix `is_resp`** per §4.3. Prefer the smallest Kiwi-local solution; do not
   patch upstream's HTTP state machine.
7. **Replace** `pkgs/mongoose/mongoose.{cpp,h}` in the tree (or regenerate the
   0144 patch as a new `0144`-style patch; keeping the cherry-pick series
   intact is preferable so `build-websdr-deb.sh`'s quilt count stays valid).
8. **Build** in the armhf chroot:
   ```bash
   bash scripts/mk-websdr-chroot.sh
   bash scripts/build-websdr-deb.sh
   ```
   The build script asserts the full quilt series applied
   (`N_PATCHES` sentinel), so a new/renamed patch must be added to
   `config/websdr/debian-patches-series`.
9. **Static gates**: `bash scripts/ci/check-trigger-paths.sh`,
   `bash scripts/ci/check-zynqsdr-abi.sh`,
   `shellcheck -S error` over `git ls-files '*.sh'`, `bash -n`.
10. **Runtime tests** per §6.
11. **Docs**: update `docs/dev/CHANGELOG.md`, this plan's status, and any
    `KNOWN-ISSUES.md` entry for the old mongoose investigation; record the
    7.24 tag/tarball hash.

## 6. Test plan

- **Frame integrity / concurrency** (the reason 0151 exists):
  `python3 scripts/test-websocket-frames.py <board-ip> 8073 120 3` — must stay
  at exit 0 with zero violations.
- **Fragmented/continuation frames**: extend the validator (or use a small
  `websockets` client) to send continuation frames, interleaved control
  frames, oversized lengths, masked server frames, and unmasked client frames;
  the 7.18/7.24 fixes are exactly in this area. Confirm clean close/error, not
  a crash.
- **HTTP parser**: large header counts, duplicated/oversized headers, chunked
  requests, multipart admin uploads; 7.24's
  `CVE-2026-141510` header-table bounds fix is in this path.
- **Admin page soak**: multiple concurrent admin tabs + the normal waterfall
  clients; watch for `mg_error`, malformed frames, dropped control messages
  (the 0152 regression).
- **Mode switching**: `web888-mode websdr` after install; WebSDR :8073 200;
  the daemon must not leave a stale mongoose connection.
- **QEMU**: `bash scripts/test-qemu.sh uboot` still reaches `web888 login:`
  (WebSDR itself is known to segfault in QEMU after login because there is no
  PL/devcfg model — that is not the gate).
- **Hardware**: install the new `web888-websdr` deb, run the admin page and
  the frame validator for at least an hour, then switch modes and back.
- If time permits, build upstream's `test/unit_test.c` against the vendored
  amalgamation on the host; it exercises WS framing and HTTP parsing directly.

## 7. Risks and rollback

- **Risk**: conflating "7.24 API" with Kiwi's 5.6-compat shims. Do not delete
  `web/web.h` shims or the 0151/0152 queue fixes; they are load-bearing.
- **Risk**: accidentally dropping `is_resp` semantics in the HTTP shim. Test
  long-poll/admin streaming, not just static pages.
- **Risk**: regenerating the 0144 patch changes line counts and the quilt
  sentinel; keep `config/websdr/debian-patches-series` and `N_PATCHES`
  consistent.
- **Rollback**: revert the branch; the package version is republished from the
  7.14 tree. No boot-chain or kernel dependency, so rollback is a deb
  downgrade/reinstall; keep the old `web888-websdr` deb for comparison.
- **Residual**: full 7.24 still is not thread-safe; 0151's architecture
  (single poll-thread sender) remains the contract.

## 8. Effort

- Merge + conflict resolution + first successful armhf build: **0.5–1 day**.
- WS/HTTP security regression tests + one hardware soak: **1–2 days**.
- Total: **~2–3 days**, medium risk. No kernel/U-Boot/FPGA changes.

## 9. Open questions for the follow-up task

1. Replace the amalgamation in place (`mongoose.cpp/h`) or rename to
   `mongoose_7.24.*`? In-place keeps the build/CMake wiring and the 0144 patch
   shape; renaming makes provenance clearer but touches CMake and the patch
   series.
2. Should upstream `cesanta/mongoose` releases be added to
   `.github/workflows/upstream-watch.yml`? Today mongoose is only updated by
   hand through Kiwi's vendored copy; a tag watcher would have flagged 7.24
   long ago. (A release watcher would also need a policy for "Kiwi still ships
   7.14".)
3. The optional HTTPS listener (`use_ssl=true`) is the only place the TLS CVEs
   matter; if it is deprecated in favour of a reverse proxy, the TLS part of
   the upgrade becomes belt-and-braces rather than urgent.

## 10. Implementation record (2026-12-05)

Branch: `mongoose-7.24`. No kernel/U-Boot/FPGA change; the only build input
that changed is `config/websdr/cherry-picks/0144-kiwi-mongoose-7.14-upgrade.patch`
(filename kept so the series/manifest references stay stable — its content is
now 7.24).

### What changed

- **7.24 source**: `cesanta/mongoose` tag `7.24`, tarball
  `https://codeload.github.com/cesanta/mongoose/tar.gz/refs/tags/7.24`,
  6,170,244 bytes, SHA256
  `0b21cc2ac2a094600d58f2bd20d42aa21ce88375adefc32af481fe89997285fb`
  (matches §3).
- **Method**: rather than resolving the 13 `git merge-file` conflicts, the
  Kiwi delta was extracted as `diff` between vanilla 7.14 and the post-0144
  (+0148) file — only **10 implementation hunks and 5 header hunks** — and each
  hunk was re-applied by hand to vanilla 7.24. The merge-file output was kept
  as a cross-check; every §4.1/§4.2 conflict is accounted for. The two
  whitespace-only header hunks (RTTHREAD block, blank line) are dropped because
  7.24 already deleted that block.
- **0144 regenerated in place**: 5.6 upstream file → 7.24 + Kiwi delta. The
  quilt series and `N_PATCHES` sentinel are unchanged (66 entries).
- **0148 not touched**: the 7.24 epoll branch keeps the `"socket error 2"`
  label (as the 7.14 port did), so the existing SO_ERROR hunk still applies
  byte-for-byte after 0144.
- **`is_resp` (was the only known source break)**: no Kiwi-local field was
  added. 7.24 tracks "response generation in progress" in `c->pfn_data`, and
  `mg_response_complete()`'s existing `mg_http_printf_chunk(mc, "")` already
  clears it (`mg_http_vprintf_chunk()` sets `c->pfn_data = NULL` for a
  zero-length chunk). `web/web_util.cpp` therefore just drops the
  `mc->is_resp = 0;` line.

### API/name breaks not listed in §4.3

| Where | Break | Fix |
|---|---|---|
| `web/web_server.cpp` (5 sites) | 7.24 moved the address bytes into `struct mg_addr { union { uint8_t ip[16]; ... } addr; }` | `mc->loc.ip` / `mc->rem.ip` → `.addr.ip`. The `%M`+`mg_print_ip` hack still works because `addr` remains the first member, so `&addr.ip[0] == (void *)&addr`. |
| `types.h` ↔ `mongoose.h` | Web-888 defines `#define B (M * K)`; 7.24's BearSSL `muladd` prototype names a parameter `B`, breaking every TU that includes `types.h` before `mongoose.h` | renamed that parameter to `src` (declaration only, no ABI change) |
| `mongoose.cpp` logging | 7.24 raised `mg_log_level` default from `MG_LL_INFO` to `MG_LL_DEBUG`; every accepted connection then logged `MG_DEBUG` lines that 7.14 did not | under `KIWISDR`, default stays `MG_LL_INFO` |
| `MG_ENABLE_PROFILE` event-name array | 7.24 added mDNS/Modbus events after `MG_EV_WAKEUP` | array extended for the new members (labels only; no runtime effect with profile off) |

### Verification performed

- Host `g++ -std=c++17 -DKIWISDR -DMG_ARCH=MG_ARCH_CUSTOM -DUSE_SSL` compile of
  the new amalgamation, plus an include-order TU (`types.h` macros before
  `mongoose.h`) — clean.
- Full armhf trixie chroot build via `scripts/build-websdr-deb.sh`: all patches
  applied per the log sentinel, `web888-websdr_2026.1020-2_armhf.deb` produced.
- Hardware (2026-12-05, `ssh -p 32200 steamedfish@192.168.27.5`): deb installed,
  `web888-websdr` active, `/admin` and `/status` 200.
  - `scripts/test-websocket-frames.py 192.168.27.5 8073 90 3`: 0 violations.
  - `scripts/test-websocket-protocol.py 192.168.27.5 8073`: all cases pass
    (fragmented/continuation sequencing, orphan continuation, mid-fragment data
    frame, interleaved ping, unmasked client frame, truncated 64-bit length,
    RSV bits, invalid UTF-8; 300-header table overflow, 64 KiB header,
    duplicate Content-Length, chunked body, unauth multipart).
  - The admin WS closing ~23 s after connect (16 frames / 109,289 bytes in the
    frame test) was reproduced **identically on the pre-upgrade 7.14 binary**;
    it is the `SET xfer_stats` unknown-command path, not a 7.24 regression.
  - Long churn soaks (4 admin clients + 2 s open/auth/close churn) were run on
    both builds. Both SEGV after ~20–30 min of churn in `_CreateTask`
    (`pthread_setname_np()` on a recycled `Tasks[]` slot) — a **pre-existing
    coroutine-layer race**, not a mongoose regression. Root cause, core stack
    and fix sketch: `KNOWN-ISSUES.md` §14. Frame integrity itself stayed at
    zero violations for the whole 30–35 min on every run.
- Not exercised: TLS listener (`use_ssl=true`), WebSDR GUI in a real browser.
  The long-soak gate is blocked by `KNOWN-ISSUES.md` §14 (churn-only trigger;
  no crash observed with normal admin traffic or an idle server).

### Answers to §9

1. **In place** — `pkgs/mongoose/mongoose.{cpp,h}` keep their names; 0144's
   patch filename also kept (content version bumped), so CMake and the series
   are untouched.
2. **Not done** — `cesanta/mongoose` is still not in `upstream-watch.yml`;
   follow-up if desired.
3. **Unchanged** — the TLS listener remains optional; the 7.24 TLS fixes are
   belt-and-braces there.
