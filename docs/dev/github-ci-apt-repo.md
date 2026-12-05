# GitHub CI + self-hosted APT repository — maintainer setup

The public GitHub mirror (`SteamedFish/web888-debian`) builds every Debian
package this project ships and publishes them to a flat APT repository on the
`gh-pages` branch under `apt/`, served at
`https://web888.steamedfish.org/apt/` (fallback:
`https://steamedfish.github.io/web888-debian/apt/`).
Design research: `docs/dev/github-ci-apt-repo-research.md` (Option A, flat
repo on gh-pages). Workflows run on pushes **to GitHub** `master` — the
forgejo primary remote has no CI.

While a custom domain is configured the github.io URL is **not** an
independent fallback: Pages 301s it to the custom domain (to `http://` while
Enforce HTTPS is off), so a custom-domain certificate failure takes both URLs
down — that is exactly what happened on 2026-11-14 (§2.3, §12, and
`KNOWN-ISSUES.md` §13).

## 1. Overview and job topology

| Workflow | Trigger | Jobs |
|---|---|---|
| `build-kernel-deb.yml` | push paths (`scripts/build-kernel-6.12.sh`, `config/kernel/**`, `config/kernel-web888-6.12.fragment`) | preflight → build → smoke → publish |
| `build-websdr-deb.yml` | push paths (`config/websdr/**`, `packaging/web888-websdr/**`, scripts) | preflight → build → publish |
| `build-redpitaya-deb.yml` | push paths (`config/redpitaya/**`, `packaging/web888-redpitaya/**`, scripts, `scripts/hw-test/si5351/**`) | preflight → build → publish |
| `build-boot-deb.yml` | push paths (`config/u-boot/**`, `packaging/web888-boot/**`, FSBL reference trees, scripts) | preflight → build → smoke → publish |
| `build-thirdparty-debs.yml` | push paths (`packaging/{libacars,dumphfdl,frpc,noip-duc,acarsdec}/**`), dispatch, `workflow_call` | detect → select → build → publish |
| `upstream-watch.yml` | daily cron `37 5 * * *`, dispatch | check (upstream pins + trixie lib watch) → rebuild / websdr-rebuild / redpitaya-rebuild (`workflow_call`) |
| `monitor-apt-repo.yml` | daily cron `17 6 * * *`, dispatch | health — TLS chain + expiry window, `InRelease` signature, `Packages.gz` hash (§12) → opens/comments/auto-closes one tracking issue |
| `build-image.yml` | `repository_dispatch` (debs-published, fired by every publish job), push paths (image machinery only — deb inputs `write-dtb.sh` / `build-kernel-6.12.sh` / `config/web888.dts` are excluded; their changes arrive via dispatch, so one push never queues two image builds), dispatch | image (build-all DEB_SOURCE=apt → QEMU uboot gate → xz) → timestamped `img-*` Release (keep 5) |

Every `publish` job is gated on the repo variable `APT_REPO_ENABLED=true` and
serialized across workflows via the shared concurrency group
`apt-repo-publish` (concurrent pushes to gh-pages would race the git push and
the `apt/Packages`/`apt/Release` index). Each build workflow also has its own
concurrency group (`build-<pkg>`) with `cancel-in-progress: false` so a
half-built deb set is never interrupted mid-publish.

Artifacts: each build job uploads `debs-<pkg>` (retention default) for the
publish job to consume.

The kernel and boot publishers insert a `smoke` job between build and
publish (`scripts/ci/qemu-smoke-deb.sh`): it assembles a card image the
DEB_SOURCE=apt way from the *published* repo, overlays the freshly built
deb into the rootfs via chroot `dpkg -i`, rebuilds the image, and requires
the `web888 login:` prompt in the QEMU serial log. Before this gate the
only QEMU check lived in `build-image.yml`, which runs *after* publish — a
deb that broke boot was already installable via `apt upgrade` by the time
the image build caught it. The websdr/redpitaya publishers have no such
gate: their debs are userspace-only and cannot break boot. The smoke gate
shares every QEMU limitation in `KNOWN-ISSUES.md` §5 — most notably it
never executes the FSBL inside `web888-boot` (hardware gate only).

Publish-window fallback: the baseline build inside the smoke gate
apt-installs the kernel release pinned in `scripts/build-kernel-6.12.sh`.
On a kernel pin bump that deb only reaches the repo once
`build-kernel-deb` finishes (~1-2 h), so every concurrently running smoke
gate would hard-fail with "Unable to locate package linux-image-<new>".
The gate therefore exports `WEB888_KERNEL_FALLBACK=latest`, which lets
`install-debs-apt.sh` substitute the newest published
`linux-image-*-web888` as the boot vehicle (with a loud warning) — the deb
under test is overlaid afterwards, so coverage is unaffected. Everything
else, notably `build-image.yml` release builds, stays strict: a missing
pinned kernel is a hard error there, never a silent downgrade.

## 2. One-time GitHub setup

### 2.1 Generate a dedicated signing key

Use a **dedicated ed25519 key** — never a personal key (research §1.3). A
throwaway subkey approach is fine too.

```sh
gpg --quick-generate-key "web888-debian APT repo <steamedfish@hotmail.com>" ed25519 sign never
# note the key ID (long fingerprint) — this becomes APT_REPO_GPG_KEY_ID
gpg --armor --export-secret-keys <key-id> > apt-repo-key.asc   # goes into the secret
gpg --armor --export <key-id> > apt-repo-pubkey.asc            # local backup; the repo exports pubkey.asc itself
```

Keep an offline backup of the key; rotating it means every device must fetch
the new `pubkey.asc`.

### 2.2 Secrets and variables

Repo → Settings → Secrets and variables → Actions:

| Kind | Name | Value |
|---|---|---|
| Secret | `APT_REPO_GPG_PRIVATE_KEY` | contents of `apt-repo-key.asc` |
| Secret | `APT_REPO_GPG_PASSPHRASE` | key passphrase (empty string if none) |
| Secret | `APT_REPO_GPG_KEY_ID` | long key ID / fingerprint |
| Variable | `APT_REPO_ENABLED` | `true` |

Publishing stays off until `APT_REPO_ENABLED=true` exists; builds still run
and upload artifacts either way.

### 2.3 Pages

**Order matters — the `gh-pages` branch must exist before you touch these
settings** (it is created by the first successful publish job), and the
**Custom domain** input only appears on Settings → Pages once a publishing
source is selected:

1. Merge + push to GitHub `master`; wait for any build workflow's publish
   job to create `gh-pages`.
2. Settings → Pages → **Deploy from a branch** → branch `gh-pages`, folder
   `/(root)`. (Neither "master `/`" — that would serve the source tree —
   nor "GitHub Actions" mode, which is for artifact-based deployments and
   does not fit a mutable, accumulating repo.)
3. **Custom domain**: enter `web888.steamedfish.org`, save, wait for the DNS
   check, then enable **Enforce HTTPS** (GitHub auto-provisions the
   certificate). Doing this AFTER step 2 keeps GitHub's auto-committed
   `CNAME` file on `gh-pages`, not on `master`.

The site serves at `https://web888.steamedfish.org/`
(fallback: `https://steamedfish.github.io/web888-debian/`).

**Homepage coexistence.** The APT repo is fully confined to the `apt/`
subdirectory (`apt/*.deb`, `apt/Packages{,.gz}`, `apt/Release`,
`apt/InRelease`, `apt/Release.gpg`, `apt/pubkey.asc`); the site root stays
free for a project homepage. The publish job is strictly incremental and
never touches files outside `apt/` — except a root-level `.nojekyll`
(Pages must serve the site as-is; harmless to the homepage). GitHub's
auto-committed `CNAME` at the root is likewise preserved.

**Certificate lifecycle — do not assume renewals happen by themselves.**
GitHub provisions and renews the Let's Encrypt certificate for the custom
domain itself, but a renewal can stall silently and then nothing on our side
breaks: only `apt` clients see it. On 2026-11-14 13:37:49 UTC the certificate
issued 2026-08-16 for `web888.steamedfish.org` expired unrenewed; every
device's `apt update` failed with
`SSL routines::certificate verify failed` until a user reported it on
2026-11-17 (postmortem: `KNOWN-ISSUES.md` §13). Observed state during that
outage: the site itself kept serving, **Enforce HTTPS was off** (`http://`
answered 200 with no redirect), and `steamedfish.github.io/web888-debian`
301'd back to the custom domain — i.e. there was no working TLS path left.

- Check the live certificate without a browser (both commands must pass):

  ```sh
  echo | openssl s_client -connect web888.steamedfish.org:443 \
            -servername web888.steamedfish.org 2>/dev/null \
    | openssl x509 -noout -subject -issuer -dates
  bash scripts/ci/check-apt-health.sh
  ```

  `monitor-apt-repo.yml` (§12) runs the same probe daily and opens a tracking
  issue as soon as the leaf is within 14 days of expiry — the actionable
  window for a re-provision.
- Remedy when the certificate is expired or is not renewing: Settings → Pages
  → **Custom domain**: clear the field and Save, re-enter
  `web888.steamedfish.org`, Save, wait for the DNS check to pass, then tick
  **Enforce HTTPS**. That re-requests the certificate (usually issued within
  minutes). Each save re-commits the `CNAME` file on `gh-pages`; keep it — the
  publish job preserves it (§2, step 3).
- Never "fix" this on the device by disabling verification
  (`Acquire::https::Verify-Peer "false"`). The repo is GPG-signed, so
  integrity does not depend on TLS, and the documented interim workaround is
  switching the sources entry to `http://` (§12, `KNOWN-ISSUES.md` §13) —
  visibly degraded, and automatically fixed once the certificate is valid.

## 3. User side (device)

```sh
curl -fsSL https://web888.steamedfish.org/apt/pubkey.asc \
  | sudo gpg --dearmor -o /usr/share/keyrings/web888.gpg
echo "deb [arch=armhf signed-by=/usr/share/keyrings/web888.gpg] https://web888.steamedfish.org/apt/ ./" \
  | sudo tee /etc/apt/sources.list.d/web888.list
sudo apt update
```

(If the custom domain is not configured, substitute
`https://steamedfish.github.io/web888-debian/apt/`.) The trailing `./` is
the flat-repo marker — there is no `dists/` tree.

## 4. Package inventory

| Package | Source | Trigger paths | Version scheme |
|---|---|---|---|
| `linux-image-6.12.118-web888` | Debian-source 6.12 (`scripts/build-kernel-6.12.sh`, pinned KVER/KREV) + `config/kernel/**` | kernel script, `config/kernel/**`, `config/kernel-web888-6.12.fragment`, `scripts/ci/**` | `<KVER>-<KREV>web888.ci<N>` via `KDEB_PKGVERSION` |
| `web888-websdr` | RaspSDR/server pinned in `config/websdr/upstream.pin` | `config/websdr/**`, `packaging/web888-websdr/**`, websdr scripts, stock bitstreams, `scripts/ci/**` | changelog version `+ci<N>` (stamp, not committed) |
| `web888-redpitaya` | RaspSDR/red-pitaya-notes pinned in `config/redpitaya/upstream.pin` | `config/redpitaya/**`, `packaging/web888-redpitaya/**`, redpitaya scripts, `scripts/hw-test/si5351/**`, `resources/redpitaya-bits/**`, `scripts/ci/**` | changelog version `+ci<N>` |
| `web888-boot` | vendored embeddedsw FSBL + mainline U-Boot v2026.10 (`config/u-boot/**`) | u-boot/fsbl/bootbin/boot-deb scripts, `config/u-boot/**`, `packaging/web888-boot/**`, `resources/reference/{embeddedsw-zynq-fsbl,redpitaya-fsbl-hooks}/**`, `scripts/ci/**` | changelog version `+ci<N>` |
| `libacars`, `dumphfdl`, `frpc`, `noip-duc`, `acarsdec` | pinned upstream tags in `packaging/<name>/upstream.pin` | `packaging/<name>/**`, `scripts/ci/**`, thirdparty workflow | `<pin version>-<pkgrev>` (+ CI run number inside `build-thirdparty-deb.sh`) |

`<N>` = `GITHUB_RUN_NUMBER`. Stamping happens in the CI checkout only via
`scripts/ci/stamp-changelog.sh` (rewrites just the first changelog line's
version); the committed changelogs keep their clean versions.

## 5. Daily watch design (upstream releases + dependency libs)

`upstream-watch.yml` runs daily (cron `37 5 * * *`) and watches two kinds of
upstream change in one `check` job, then commits and triggers rebuilds.

**Commits pushed with `GITHUB_TOKEN` never trigger other workflows** (GitHub
recursion guard) — so no watch commit can start a path-filtered build on its
own. Every rebuild is therefore invoked via `workflow_call`, and every caller
job carries `secrets: inherit` (the publish jobs need the `APT_REPO_GPG_*`
secrets; called workflows receive no secrets by default). The caller jobs
also carry a job-level `permissions` block (`contents: write` +
`actions: write`): under `workflow_call` the called workflow only receives
the calling job's token scope, unlisted scopes default to `none`, and
permissions can only be downgraded (never elevated) downstream — so each
caller must match the scope its called publisher declares, scoped per job
(not workflow-wide) to keep the `check` job at `actions: none`.

### 5.1 Upstream release watch

`scripts/ci/check-upstream.sh <name>` output is compared against the
`version:` line of each `packaging/<name>/upstream.pin`; bumps are committed
to `master` as `github-actions[bot]`. The `rebuild` job invokes
`build-thirdparty-debs.yml` with the comma-separated changed package list as
the `package` input (the reusable workflow accepts `all`, a single name, or a
comma list; `dumphfdl` always implies `libacars` since dumphfdl links against
the libacars debs built into the same output dir).

### 5.2 Dependency library watch

Trixie is a rolling target for us: a library transition in the archive (say
`libacars2 2.2.1-1 → 2.2.1-2`) silently changes what `${shlibs:Depends}`
resolves to at the next build, and a stale build can become uninstallable for
fully-upgraded users. The watch therefore also tracks the **runtime libraries
our packages link against**:

- `packaging/deps-snapshot.conf` — the watch list: `<pkg-key>: <lib> ...`
  lines naming the trixie armhf binary packages to track per package
  (soname-versioned names like `libconfig++11`, `libcurl4t64`; verified
  against the trixie armhf archive). `frpc`/`noip-duc` are static — nothing
  tracked.
- `scripts/ci/check-deps.sh <pkg-key|ALL>` — fetches the trixie
  `binary-armhf` Packages indices (`main contrib non-free`,
  `$DEBIAN_MIRROR`, cached daily under `~/.cache/web888`) and prints current
  `lib=version` pairs. `ALL` prints exactly the state-file format. A tracked
  library disappearing from the archive (soname bump) fails loudly — that is
  the signal to update the conf.
- `packaging/deps-snapshot.txt` — the committed state: one
  `pkg-key: lib=version ...` line per package. It lives at `packaging/` root
  deliberately: it matches **no** per-package push path filter, so watch
  commits never cause push-trigger rebuild loops.

When the freshly resolved versions differ from the state file:

- **third-party package** (`libacars`, `dumphfdl`, `acarsdec`): `pkgrev:` in its
  `upstream.pin` is bumped by 1 (packaging revision = "rebuilt against newer
  libs"), the package joins the `rebuild` job's package list (union with the
  upstream-bumped list).
- **own package** (`web888-websdr`, `web888-redpitaya`): no pin to bump —
  the `websdr-rebuild` / `redpitaya-rebuild` jobs invoke
  `build-websdr-deb.yml` / `build-redpitaya-deb.yml` via `workflow_call`
  (both declare a no-input `workflow_call` trigger for exactly this). Their
  version moves via the `+ci<N>` suffix at build time.
- `deps-snapshot.txt` (plus any pin bumps) is updated in the same commit,
  with a message like
  `upstream-watch: trixie lib refresh (libacars: libxml2 2.12.7-1 -> 2.12.7-2)`.

First-run bootstrap: if `deps-snapshot.txt` is absent/empty, the job seeds it
with the current versions and commits **without** triggering any rebuild —
avoids a one-time thundering herd of rebuilds when the feature lands.

### 5.3 Mirror-divergence operational note

Watch commits land on **GitHub** `master`, but the GitHub repo is a mirror
published from the forgejo primary. When republishing the mirror from forgejo,
**merge these bot commits back** (or cherry-pick them onto the forgejo branch
being published) — otherwise the next force-publish drops the pin bumps and
`deps-snapshot.txt`, and the watch will re-bump/re-bootstrap on its next run.

## 6. Dependency versioning policy

- Packages are **always built against a fully-upgraded trixie chroot** —
  `scripts/mk-websdr-chroot.sh` and `scripts/ci/mk-build-chroot.sh` run
  `apt-get update` + `apt-get -y full-upgrade` on both create and reuse, so
  every build sees the current archive. `${shlibs:Depends}` therefore emits
  `>=` minimums matching the current archive:
  fully-upgraded users stay installable (no stale pins against vanished
  versions), and not-yet-upgraded users are **forced to upgrade the lib**
  alongside — never installable-but-broken.
- `scripts/ci/update-apt-repo.sh` keeps the **last 4 versions** of every
  package, so users pinned on an older lib set keep a matching older deb for
  as long as it survives pruning.
- **Version monotonicity is guaranteed by the always-increasing `+ci<N>` /
  `ci<N>` suffix** (`N` = `GITHUB_RUN_NUMBER`) — even if pin state ever
  regresses (e.g. a mirror republish that drops watch commits), the rebuilt
  deb still sorts newer than anything previously published, so `apt upgrade`
  never moves a user backwards.
- The daily dependency-lib watch (§5.2) closes the remaining gap: an archive
  lib refresh triggers a rebuild within a day instead of waiting for the next
  packaging change.

## 7. Pruning and retention

`scripts/ci/update-apt-repo.sh` prunes each package on every publish, keeping
the **4 newest versions** (`KEEP_VERSIONS`, compared with
`dpkg --compare-versions`) **plus every version first published within the
last 90 days** (`KEEP_DAYS`). First-seen dates live in
`apt/version-dates.txt` on gh-pages (one `<stem> <YYYY-MM-DD>` line per deb,
UTC, committed alongside `Packages`); a missing entry gets today's date, so
pre-existing versions survive one full window before age-based pruning bites.

Rationale for the age dimension: GitHub Pages serves no download statistics,
so "first-published date" is the available proxy for "has users" — a user can
only be running a version they could apt-install, i.e. a recently published
one. Old versions must stay fetchable for debugging user reports (and any
version can additionally be rebuilt from git: committed changelog version +
pin state). Size stays bounded: the kernel deb is the largest artifact
(~10–30 MB), and even a busy 90-day window stays well under the **1 GB Pages
site limit**. If the site ever approaches the limit, drop `KEEP_DAYS` or
`KEEP_VERSIONS` in the workflow env. Pages soft bandwidth is 100 GB/month —
irrelevant at our fleet size.

## 8. Open items

- **`noip-duc` redistribution license**: upstream is PROPRIETARY — verify
  that rebuilding and redistributing the binary deb from our repo is
  permitted before enabling it in the thirdparty build (research §1.7
  licensing note).

  Done since this list was first written: the pre-publish QEMU smoke gate
  for `web888-boot` (§1) and the image build workflow consuming the repo
  (§11) — both formerly listed here as part 2.

## 9. Postmortem: host /dev deletion via scratch chroot (2026-08-16)

During local repro of the FSBL runner failure, a debootstrap chroot under
`.tmp/noble` was left behind by a killed tmux session with its bind mounts
(`/dev`, `/dev/pts`, `/proc`, `/sys`) still active. A later `rm -rf
.tmp/noble` in the repro script traversed the orphaned `/dev` bind mount and
deleted the HOST's device nodes; a root-shell redirect then recreated
`/dev/null` as a regular 644 file, which broke every new shell/process on the
host (`PermissionDenied` on spawn) until the server was rebooted.

Contributing factors: `tmux kill-session` leaves long-running sudo children
(and their mounts) alive; `.tmp/` is the project scratch dir so bind mounts
there are invisible to later cleanup; `rm -rf` gives no warning when crossing
into a mount.

Prevention (hard rule in AGENTS.md — "Hard constraints"): scratch chroots
with bind mounts live under `/tmp`, not `.tmp/`; any cleanup of a directory
that ever held bind mounts must `umount -R` it and verify with
`mountpoint -q` before `rm -rf`; repro scripts must unmount via an EXIT trap.
CI itself was never affected — this was host-side repro tooling only.

## 10. Push efficiency: input-hash preflight skip

Every push to `master` that touches a workflow's path filter queues a build —
kernel and websdr builds take 30-60 minutes, so pushes that only re-trigger
via shared infrastructure wasted runner hours. Two guards keep CI quiet:

1. **Tightened path filters.** The broad `scripts/ci/**` glob is gone from
   build triggers. Each workflow lists only the CI scripts its *build* job
   actually uses (`stamp-changelog.sh` everywhere; plus
   `mk-build-chroot.sh`/`build-thirdparty-deb.sh` for thirdparty). Editing
   publish-only or watch-only scripts (`update-apt-repo.sh`,
   `check-upstream.sh`, `check-deps.sh`) no longer rebuilds anything.

2. **Input-hash preflight skip.** The four own-deb workflows start with a
   `preflight` job running `scripts/ci/preflight-skip.sh`: it hashes the git
   tree objects of every input path at HEAD and compares the result against
   `apt/build-manifest.json` on the gh-pages branch, where the publish job
   records the hash of every build it actually published. Match → the build
   (and publish) jobs are skipped; the repo already carries debs built from
   exactly these inputs. The hash keys on tree *content*, not commits — a
   revert or a merge that lands the tree back on a previously published state
   skips cleanly.

   Never skipped: `workflow_dispatch` and `workflow_call` (upstream-watch
   trixie-lib rebuilds change no repo file — the input hash is unchanged but
   the build must run), and any state where the manifest is missing or
   unreadable (nothing published yet — the first full population must run).
   `build-thirdparty-debs.yml` keeps its per-package `detect` job instead of
   a preflight; its path filter is already per-package.

## 11. Image releases (build-image.yml)

`build-image.yml` turns the APT repo into a downloadable artifact: it runs
`DEB_SOURCE=apt bash scripts/build-all.sh` (all project debs install from
the repo — no local deb builds), gates on the QEMU uboot boot test (the
serial log must reach the `web888 login:` prompt; test-qemu.sh itself
always exits 0, so the workflow greps the log), xz-compresses, and
publishes a GitHub Release tagged `img-YYYYMMDD-HHMMSSZ` (UTC) with the
stable asset name `web888-debian-uboot.img.xz`.

- **Auto-refresh on new debs**: every deb publish job fires
  `repository_dispatch` (type `debs-published`) right after its gh-pages
  push; build-image.yml listens for it. repository_dispatch is one of the
  two events GITHUB_TOKEN may fire, hence `actions: write` in the deb
  workflows. The image build always installs the *latest* repo debs at
  build time, and the `image-build` concurrency group keeps at most one
  running + one pending build, so a burst of dispatches collapses to a
  single rebuild with the freshest packages.
- **Push trigger** only covers the image machinery itself (build-all /
  build-image / initramfs / configure-rootfs / install-debs-apt /
  setup-apt-repo / test-qemu / apt-repo key / the workflow file) — deb
  content changes never rebuild the image via push; they arrive via
  dispatch. Deb *inputs* (write-dtb.sh, build-kernel-6.12.sh, web888.dts)
  are deliberately excluded: listing them would double-trigger one image
  build per push on top of the publisher's dispatch.
- **Package-only push** (`[no image]` in the HEAD commit message): deb
  workflows still build and publish their APT packages, but both the
  push-triggered image run and the later `debs-published` dispatch skip the
  image job. This permits a source/package roll-out without a new GitHub
  Release. Keep the marker at master HEAD until all deb workflows have
  dispatched; a later normal commit is enough to allow future releases, or
  run `build-image` manually as the explicit override.
- **CDN index race**: the APT repo sits behind Cloudflare, so right after
  a gh-pages publish an edge node can briefly serve a stale `Packages.gz`
  against the new `Release` file, and apt hard-fails ("File has unexpected
  size … Mirror sync in progress?"). `install-debs-apt.sh` retries
  `apt-get update` (20 × 30 s ≈ one edge-cache TTL) to ride out the
  window; a CDN-side cache-bypass rule for `/apt/*` would remove it
  entirely.
- **Permalink**: `/releases/latest` always points at the newest image, so
  `https://github.com/SteamedFish/web888-debian/releases/latest/download/web888-debian-uboot.img.xz`
  never changes. Old `img-*` releases are pruned: the newest 5 always stay,
  older ones only if nobody ever downloaded them (fail-safe: undeterminable
  download count → keep).
- The job is gated on `vars.APT_REPO_ENABLED == 'true'` like the publish
  jobs; forks skip it.

## 12. Availability monitoring (`monitor-apt-repo.yml`)

Why: nothing used to verify the repo's **transport**. The deb workflows curl
`apt/InRelease` only inside their own preflight, i.e. only when a build runs,
so a broken certificate stayed invisible for three days (2026-11-14 → 17,
`KNOWN-ISSUES.md` §13) while every device's `apt update` warned.

`monitor-apt-repo.yml` runs daily (`cron 17 6 * * *`, plus dispatch) and is
gated on `vars.APT_REPO_ENABLED == 'true'` like the publishers. It executes
`scripts/ci/check-apt-health.sh`, which reports **every** fault it finds
instead of stopping at the first:

| check | failure it catches |
|---|---|
| TLS chain vs. the system trust store, and leaf expiry within `CERT_WARN_DAYS` (14) | expired/unrenewed Pages certificate (the 2026-11 incident), wrong hostname, untrusted chain |
| `InRelease` fetched with strict TLS, signature verified against the published `apt/pubkey.asc` | changed or rolled-back signing key, substituted/truncated index |
| `Packages.gz` fetched and compared (SHA256 + size) with the hash in `InRelease` | stale index/object pair — the CDN race in §11 |

It deliberately has no `push`/`pull_request` triggers:
`scripts/ci/check-trigger-paths.sh` gates the exact union of the six deb
workflows' `push.paths`, and a monitor must not join that union.

Issue handling (needs `issues: write`): on failure it opens one issue titled
`APT repo unhealthy: <url>` — or comments on it if already open, so a
multi-day outage does not spawn a pile of issues — with the probe log and the
run link; when the probe passes again the same workflow closes that issue.

Operational notes:

- Target URL: repository variable `WEB888_APT_URL`, default
  `https://web888.steamedfish.org/apt` — the URL baked into every image.
  Override it only for deliberate experiments (an alternate mirror, a
  staging host): the github.io URL is *not* a substitute while the custom
  domain is broken, because Pages 301s it back to the custom domain.
- Local run (same output CI sees):
  `bash scripts/ci/check-apt-health.sh [URL] [WARN_DAYS]` — exit 0 healthy,
  1 unhealthy. An `http://` URL skips the TLS check with a warning, which is
  also how the checks 2–3 code paths are tested without a certificate.
- Interpreting a red run: a TLS failure means "re-provision the Pages
  certificate" (§2.3). The only client-side workaround is switching the
  sources entry to `http://`; do not add `trusted=yes`, and do not disable
  peer verification — the repo is GPG-signed, so apt verifies `InRelease`
  either way and `http://` keeps that verification intact.
- If Pages certificate provisioning keeps stalling, fronting the hostname
  with a proxy that manages its own certificate (the apex `steamedfish.org`
  already runs on Cloudflare) is the structural fix; tracked in `TODO.md`.
