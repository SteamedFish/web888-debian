#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-or-later
#
# test-check-web888-ng-upstream.sh — self-test for check-web888-ng-upstream.sh.
#
# Feeds saved GitHub-releases JSON fixtures through the checker via its
# CHECK_WEB888_NG_RELEASES_JSON hook (no network) and proves:
#   1. prerelease-flagged releases ARE candidates (/releases/latest would
#      miss every one of them — that is the whole point of this watcher);
#   2. draft releases are excluded even when listed;
#   3. non-semver tags are excluded;
#   4. forward-only: older-than-pin and equal-to-pin tags are not selected;
#   5. semver prerelease suffix ordering (v0.6.0-rc1 < v0.6.0);
#   6. pinned-pair merge lines: only the advanced side's keys are emitted;
#   7. lane-A pin format (WEB888_NG_VERSION without 'v', WEB888_NGHW_* for
#      the hw side) is read and matched correctly;
#   8. --full-pin hw STOCK-ASSET SKIP: a newest hw release whose SHA256SUMS
#      lacks the stock bitstreams is warned about on stderr and skipped
#      (exit 0, no WEB888_NGHW_* stdout), while the ng side still emits its
#      complete key set (--full-pin all); a hw release WITH the stock assets
#      still bumps normally; genuine failures (no SHA256SUMS asset) still
#      exit 1.
#
# --full-pin needs a network; the tests use CHECK_WEB888_NG_FULLPIN_STUB=1
# (source-tarball hashes become sha256 of the URL) and point the fixture's
# SHA256SUMS asset at a local file:// URL, so SHA256SUMS parsing is real.
#
# Exits non-zero on any violated expectation.

set -euo pipefail

SCRIPT="$(cd "$(dirname "$0")" && pwd)/check-web888-ng-upstream.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# Fixture release stream. API order here is deliberately NOT semver order
# (GitHub orders by creation time); the checker must sort by semver itself.
cat > "$TMP/fixtures.json" <<'JSON'
{
  "jeskko/web888-ng": [
    {"tag_name": "v0.5.0", "draft": false, "prerelease": true,  "published_at": "2026-10-20T00:00:00Z"},
    {"tag_name": "nightly-20261030", "draft": false, "prerelease": true, "published_at": "2026-10-30T00:00:00Z"},
    {"tag_name": "v0.6.0", "draft": false, "prerelease": true,  "published_at": "2026-10-30T19:00:00Z"},
    {"tag_name": "v0.4.0", "draft": false, "prerelease": false, "published_at": "2026-10-15T00:00:00Z"},
    {"tag_name": "v0.7.0-rc1", "draft": false, "prerelease": true, "published_at": "2026-11-01T00:00:00Z"},
    {"tag_name": "v0.8.0-secret", "draft": true, "prerelease": false, "published_at": "2026-11-02T00:00:00Z"}
  ],
  "jeskko/web888-ng-hw": [
    {"tag_name": "v0.2.0", "draft": false, "prerelease": true, "published_at": "2026-10-28T00:00:00Z"},
    {"tag_name": "v0.3.0", "draft": false, "prerelease": true, "published_at": "2026-10-30T00:00:00Z"},
    {"tag_name": "v0.4.0", "draft": true, "prerelease": true, "published_at": "2026-11-01T00:00:00Z"}
  ]
}
JSON

# Pin-file sandbox in the lane-A format: config/web888-ng/pins.env with
# VERSION (no leading 'v') and the WEB888_NGHW_* hw-side key prefix.
make_sandbox() { # make_sandbox <ng-version> <hw-version>
    local dir="$TMP/sandbox-$1-$2"
    mkdir -p "$dir/config/web888-ng"
    {
        echo "WEB888_NG_VERSION=$1"
        echo "WEB888_NG_COMMIT=0000000000000000000000000000000000000001"
        echo "WEB888_NGHW_VERSION=$2"
        echo "WEB888_NGHW_COMMIT=0000000000000000000000000000000000000002"
    } > "$dir/config/web888-ng/pins.env"
    echo "$dir"
}

fail() { echo "FAIL: $*" >&2; echo "--- stderr ---" >&2; cat "$TMP/stderr.log" >&2; exit 1; }

# Case 1: prerelease candidates win; draft v0.8.0-secret excluded; newest
# non-draft (v0.7.0-rc1) selected over pin 0.6.0.
S=$(make_sandbox 0.6.0 0.3.0)
cd "$S"
set +e
out=$(CHECK_WEB888_NG_RELEASES_JSON="$TMP/fixtures.json" bash "$SCRIPT" ng 2>"$TMP/stderr.log")
RC=$?
set -e
[[ $RC -eq 0 ]] || fail "case 1: expected rc 0, got $RC"
[[ $out == "WEB888_NG_TAG=v0.7.0-rc1"$'\n'"WEB888_NG_COMMIT=unresolved-fixture" ]] \
    || fail "case 1: expected 'WEB888_NG_TAG=v0.7.0-rc1' + fixture commit line, got: $out"
grep -q "excluded 1 draft" "$TMP/stderr.log" \
    || fail "case 1: draft exclusion not logged"
grep -q "nightly-20261030" "$TMP/stderr.log" \
    || fail "case 1: non-semver tag not logged as skipped"
echo "ok   [prerelease candidate + draft excluded + non-semver skipped]"

# Case 2: forward-only — pin already at newest non-draft, nothing emitted.
S=$(make_sandbox 0.7.0-rc1 0.3.0)
cd "$S"
set +e
out=$(CHECK_WEB888_NG_RELEASES_JSON="$TMP/fixtures.json" bash "$SCRIPT" ng 2>"$TMP/stderr.log")
RC=$?
set -e
[[ $RC -eq 0 ]] || fail "case 2: expected rc 0, got $RC"
[[ -z $out ]] || fail "case 2: expected no output for up-to-date pin, got: $out"
echo "ok   [forward-only: up-to-date pin selects nothing]"

# Case 3: equal numeric triple, prerelease suffix below release — pin
# v0.6.0-rc1 must not reselect v0.6.0-rc1, and v0.6.0 must not be skipped
# in favour of v0.7.0-rc1... i.e. the next strictly newer is selected.
S=$(make_sandbox 0.6.0-rc1 0.3.0)
cd "$S"
set +e
out=$(CHECK_WEB888_NG_RELEASES_JSON="$TMP/fixtures.json" bash "$SCRIPT" ng 2>"$TMP/stderr.log")
RC=$?
set -e
[[ $RC -eq 0 ]] || fail "case 3: expected rc 0, got $RC"
[[ $(head -n1 <<<"$out") == "WEB888_NG_TAG=v0.7.0-rc1" ]] \
    || fail "case 3: expected v0.7.0-rc1 (v0.6.0 > v0.6.0-rc1, already pinned), got: $out"
echo "ok   [prerelease suffix ordering: v0.6.0 > v0.6.0-rc1]"

# Case 4: bootstrap (no pin file) selects the newest non-draft release.
S="$TMP/sandbox-none"
mkdir -p "$S/config/web888-ng"
cd "$S"
set +e
out=$(CHECK_WEB888_NG_RELEASES_JSON="$TMP/fixtures.json" bash "$SCRIPT" hw 2>"$TMP/stderr.log")
RC=$?
set -e
[[ $RC -eq 0 ]] || fail "case 4: expected rc 0, got $RC"
[[ $(head -n1 <<<"$out") == "WEB888_NGHW_TAG=v0.3.0" ]] \
    || fail "case 4: expected WEB888_NGHW_TAG=v0.3.0 (draft v0.4.0 excluded), got: $out"
echo "ok   [bootstrap: newest non-draft selected, draft excluded]"

# Case 5: pinned pair — ng advanced, hw pinned at newest: only WEB888_NG_*
# (ng side) keys are emitted; the caller retains the hw pins verbatim.
S=$(make_sandbox 0.5.0 0.3.0)
cd "$S"
set +e
out=$(CHECK_WEB888_NG_RELEASES_JSON="$TMP/fixtures.json" bash "$SCRIPT" all 2>"$TMP/stderr.log")
RC=$?
set -e
[[ $RC -eq 0 ]] || fail "case 5: expected rc 0, got $RC"
[[ $(head -n1 <<<"$out") == "WEB888_NG_TAG=v0.7.0-rc1" && $out != *NGHW* ]] \
    || fail "case 5: expected only the ng side (hw up to date), got: $out"
echo "ok   [pinned pair: only the advanced side's keys emitted]"

# Case 6: dry-run selects nothing and prints the candidate table including
# prerelease markers.
S=$(make_sandbox 0.6.0 0.3.0)
cd "$S"
set +e
out=$(CHECK_WEB888_NG_RELEASES_JSON="$TMP/fixtures.json" bash "$SCRIPT" --dry-run ng 2>"$TMP/stderr.log")
RC=$?
set -e
[[ $RC -eq 0 ]] || fail "case 6: expected rc 0, got $RC"
[[ $out != *"WEB888_NG_TAG="* && $out != *"VERSION="* ]] \
    || fail "case 6: dry-run must not emit machine lines: $out"
grep -q "v0.7.0-rc1  prerelease=true  newer-than-pin" <<<"$out" \
    || fail "case 6: dry-run table missing prerelease candidate: $out"
grep -q "v0.4.0  prerelease=false  older-than-pin" <<<"$out" \
    || fail "case 6: dry-run table missing older pin marker: $out"
echo "ok   [dry-run: candidate table, no selection]"

# Case 7: --full-pin is rejected in fixture mode (no download/hashing).
S=$(make_sandbox 0.6.0 0.3.0)
cd "$S"
set +e
CHECK_WEB888_NG_RELEASES_JSON="$TMP/fixtures.json" bash "$SCRIPT" --full-pin ng \
    2>"$TMP/stderr.log"
RC=$?
set -e
[[ $RC -eq 2 ]] || fail "case 7: expected rc 2 for --full-pin with fixtures, got $RC"
echo "ok   [--full-pin rejected in fixture mode]"

# --- --full-pin fixtures ---------------------------------------------------
# Asset contents for the hw side's SHA256SUMS, served over file:// so the
# checker's real fetch/parse path runs without network.
HF_SHA=1111111111111111111111111111111111111111111111111111111111111111
VHF_SHA=2222222222222222222222222222222222222222222222222222222222222222
WNS_SHA=3333333333333333333333333333333333333333333333333333333333333333
LIC_SHA=4444444444444444444444444444444444444444444444444444444444444444
cat > "$TMP/SHA256SUMS-stock" <<EOF
$HF_SHA  websdr_hf.bit
$VHF_SHA  websdr_vhf.bit
$WNS_SHA  wns.txt
$LIC_SHA  licence.txt
EOF
# Upstream v0.6.0 shape: channelizer bitstreams only.
cat > "$TMP/SHA256SUMS-pfb-only" <<'EOF'
5555555555555555555555555555555555555555555555555555555555555555  websdr_pfb.bit
6666666666666666666666666666666666666666666666666666666666666666  websdr_pfb_vhf.bit
EOF

# ng 0.21.0 available; hw newest is v0.6.0 (pfb only) with v0.5.0 as the last
# release that still shipped websdr_hf.bit.
cat > "$TMP/fixtures-stock-missing.json" <<JSON
{
  "jeskko/web888-ng": [
    {"tag_name": "v0.20.0", "draft": false, "prerelease": true, "published_at": "2026-11-20T00:00:00Z"},
    {"tag_name": "v0.21.0", "draft": false, "prerelease": true, "published_at": "2026-12-03T00:00:00Z"}
  ],
  "jeskko/web888-ng-hw": [
    {"tag_name": "v0.3.0", "draft": false, "prerelease": true, "published_at": "2026-10-30T00:00:00Z",
     "assets": [{"name": "websdr_hf.bit", "browser_download_url": "file://$TMP/none-v030.bin"},
                {"name": "websdr_vhf.bit", "browser_download_url": "file://$TMP/none-v030.bin"},
                {"name": "SHA256SUMS", "browser_download_url": "file://$TMP/SHA256SUMS-stock"}]},
    {"tag_name": "v0.5.0", "draft": false, "prerelease": true, "published_at": "2026-11-10T00:00:00Z",
     "assets": [{"name": "websdr_hf.bit", "browser_download_url": "file://$TMP/none-v050.bin"},
                {"name": "websdr_vhf.bit", "browser_download_url": "file://$TMP/none-v050.bin"},
                {"name": "SHA256SUMS", "browser_download_url": "file://$TMP/SHA256SUMS-stock"}]},
    {"tag_name": "v0.6.0", "draft": false, "prerelease": true, "published_at": "2026-12-03T00:00:00Z",
     "assets": [{"name": "websdr_pfb.bit", "browser_download_url": "file://$TMP/none-pfb.bin"},
                {"name": "websdr_pfb_vhf.bit", "browser_download_url": "file://$TMP/none-pfb.bin"},
                {"name": "wns.txt", "browser_download_url": "file://$TMP/none-w.txt"},
                {"name": "licence.txt", "browser_download_url": "file://$TMP/none-l.txt"},
                {"name": "SHA256SUMS", "browser_download_url": "file://$TMP/SHA256SUMS-pfb-only"}]}
  ]
}
JSON

# Same, but the newest hw release (v0.5.0) DOES carry the stock assets.
cat > "$TMP/fixtures-stock-present.json" <<JSON
{
  "jeskko/web888-ng": [
    {"tag_name": "v0.20.0", "draft": false, "prerelease": true, "published_at": "2026-11-20T00:00:00Z"}
  ],
  "jeskko/web888-ng-hw": [
    {"tag_name": "v0.3.0", "draft": false, "prerelease": true, "published_at": "2026-10-30T00:00:00Z",
     "assets": [{"name": "SHA256SUMS", "browser_download_url": "file://$TMP/SHA256SUMS-stock"}]},
    {"tag_name": "v0.5.0", "draft": false, "prerelease": true, "published_at": "2026-11-10T00:00:00Z",
     "assets": [{"name": "websdr_hf.bit", "browser_download_url": "file://$TMP/none-v050.bin"},
                {"name": "websdr_vhf.bit", "browser_download_url": "file://$TMP/none-v050.bin"},
                {"name": "SHA256SUMS", "browser_download_url": "file://$TMP/SHA256SUMS-stock"}]}
  ]
}
JSON

# Genuine failure shape: newest hw release has no SHA256SUMS asset at all.
cat > "$TMP/fixtures-no-sums.json" <<'JSON'
{
  "jeskko/web888-ng": [],
  "jeskko/web888-ng-hw": [
    {"tag_name": "v0.6.0", "draft": false, "prerelease": true, "published_at": "2026-12-03T00:00:00Z",
     "assets": [{"name": "websdr_pfb.bit", "browser_download_url": "file:///dev/null"}]}
  ]
}
JSON

# Case 8: --full-pin all, newest hw release has no stock bitstreams.
# The hw side is skipped (warning on stderr, no hw keys) and the ng side
# still emits its complete key set; overall exit status stays 0.
S=$(make_sandbox 0.20.0 0.3.0)
cd "$S"
NG_URL="https://codeload.github.com/jeskko/web888-ng/tar.gz/refs/tags/v0.21.0"
NG_SHA_STUB=$(printf '%s' "$NG_URL" | sha256sum | cut -d' ' -f1)
set +e
out=$(CHECK_WEB888_NG_RELEASES_JSON="$TMP/fixtures-stock-missing.json" \
      CHECK_WEB888_NG_FULLPIN_STUB=1 \
      bash "$SCRIPT" --full-pin all 2>"$TMP/stderr.log")
RC=$?
set -e
expected="WEB888_NG_VERSION=0.21.0
WEB888_NG_COMMIT=unresolved-fixture
WEB888_NG_TARBALL=web888-ng-v0.21.0.tar.gz
WEB888_NG_TARBALL_URL=$NG_URL
WEB888_NG_SHA256=$NG_SHA_STUB"
[[ $RC -eq 0 ]] || fail "case 8: expected rc 0 (hw skip must not fail), got $RC"
[[ $out == "$expected" ]] \
    || fail "case 8: expected only the complete ng key set, got: $out"
[[ $out != *WEB888_NGHW* && $out != *WEB888_BITSTREAM* ]] \
    || fail "case 8: hw skip must emit no hw pin keys: $out"
grep -q '^::warning::' "$TMP/stderr.log" \
    || fail "case 8: missing ::warning:: annotation on stderr"
grep -q 'v0\.6\.0' "$TMP/stderr.log" || fail "case 8: warning lacks the selected tag"
grep -q 'websdr_hf\.bit, websdr_vhf\.bit, wns\.txt, licence\.txt' "$TMP/stderr.log" \
    || fail "case 8: warning lacks the missing asset list"
grep -q 'hw pin at v0\.3\.0' "$TMP/stderr.log" \
    || fail "case 8: warning lacks the current hw pin"
grep -q 'last published in v0\.5\.0' "$TMP/stderr.log" \
    || fail "case 8: warning lacks the last stock release"
echo "ok   [--full-pin all: hw stock-asset skip warns, ng still bumps]"

# Case 9: hw release WITH the stock assets still bumps exactly as before.
S=$(make_sandbox 0.20.0 0.3.0)
cd "$S"
set +e
out=$(CHECK_WEB888_NG_RELEASES_JSON="$TMP/fixtures-stock-present.json" \
      CHECK_WEB888_NG_FULLPIN_STUB=1 \
      bash "$SCRIPT" --full-pin hw 2>"$TMP/stderr.log")
RC=$?
set -e
[[ $RC -eq 0 ]] || fail "case 9: expected rc 0, got $RC"
[[ $(grep -c '^WEB888_' <<<"$out") -eq 16 ]] \
    || fail "case 9: expected the full 16-key hw set, got: $out"
grep -qx 'WEB888_NGHW_VERSION=0.5.0' <<<"$out" \
    || fail "case 9: expected WEB888_NGHW_VERSION=0.5.0, got: $out"
grep -qx "WEB888_BITSTREAM_HF_SHA256=$HF_SHA" <<<"$out" \
    || fail "case 9: expected the SHA256SUMS hf hash, got: $out"
grep -qx "WEB888_NGHW_LICENCE_SHA256=$LIC_SHA" <<<"$out" \
    || fail "case 9: expected the SHA256SUMS licence hash, got: $out"
! grep -q '::warning::' "$TMP/stderr.log" \
    || fail "case 9: no warning expected when stock assets are present"
echo "ok   [--full-pin hw: stock assets present -> normal bump]"

# Case 10: --full-pin hw alone with the assets missing: skip, exit 0, no keys.
S=$(make_sandbox 0.20.0 0.3.0)
cd "$S"
set +e
out=$(CHECK_WEB888_NG_RELEASES_JSON="$TMP/fixtures-stock-missing.json" \
      CHECK_WEB888_NG_FULLPIN_STUB=1 \
      bash "$SCRIPT" --full-pin hw 2>"$TMP/stderr.log")
RC=$?
set -e
[[ $RC -eq 0 ]] || fail "case 10: expected rc 0 for a skip, got $RC"
[[ -z $out ]] || fail "case 10: skip must emit nothing on stdout, got: $out"
grep -q '^::warning::' "$TMP/stderr.log" \
    || fail "case 10: missing ::warning:: annotation on stderr"
echo "ok   [--full-pin hw: missing stock assets -> skip, exit 0, no keys]"

# Case 11: no SHA256SUMS asset at all is a genuine failure, not a skip.
S=$(make_sandbox 0.20.0 0.3.0)
cd "$S"
set +e
out=$(CHECK_WEB888_NG_RELEASES_JSON="$TMP/fixtures-no-sums.json" \
      CHECK_WEB888_NG_FULLPIN_STUB=1 \
      bash "$SCRIPT" --full-pin hw 2>"$TMP/stderr.log")
RC=$?
set -e
[[ $RC -eq 1 ]] || fail "case 11: expected rc 1 for missing SHA256SUMS, got $RC"
[[ -z $out ]] || fail "case 11: failure must emit nothing on stdout, got: $out"
grep -q 'no SHA256SUMS asset' "$TMP/stderr.log" \
    || fail "case 11: missing SHA256SUMS failure not logged"
echo "ok   [--full-pin hw: no SHA256SUMS asset -> genuine failure (rc 1)]"

echo "PASS: all check-web888-ng-upstream.sh fixtures behave as expected"
