#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-or-later
#
# check-apt-health.sh — end-to-end availability probe for the published flat
# APT repository (gh-pages `apt/`, served at https://web888.steamedfish.org/apt/).
#
# Why this exists: on 2026-11-14 the GitHub-Pages-managed certificate for
# web888.steamedfish.org expired and GitHub did not renew it. Nothing probed
# the repo's transport, so every device logged `apt update` warnings
# ("SSL routines::certificate verify failed") for three days; the first report
# came from a user (docs/dev/KNOWN-ISSUES.md §13). This is the probe that the
# daily monitor-apt-repo.yml runs, and it is also usable by hand.
#
# Checks, in order — every check is attempted so one run reports every fault:
#   1. TLS: the chain for the repo hostname verifies against the system trust
#      store, and the leaf does not expire within WARN_DAYS (default 14).
#      Expiring within WARN_DAYS is a failure, not a note: that is the window
#      in which the certificate must be re-provisioned (github-ci-apt-repo.md
#      §2.3).
#   2. InRelease: fetched with strict TLS and its OpenPGP signature verified
#      against the published `apt/pubkey.asc` — the same key users pin via
#      `signed-by`. Catches a changed/rolled-back signing key and a truncated
#      or substituted index.
#   3. Packages.gz: fetched and compared (SHA256 + size) with the hash in
#      InRelease. Catches a stale index/object pair — the CDN race described in
#      github-ci-apt-repo.md §11.
#
# Usage: check-apt-health.sh [REPO_URL] [WARN_DAYS]
#   REPO_URL   default https://web888.steamedfish.org/apt
#   WARN_DAYS  default 14
#   An http:// REPO_URL skips check 1 with a warning (local dry runs, and the
#   documented interim workaround while a custom-domain certificate is broken).
#
# Exit: 0 = healthy, 1 = unhealthy. Requires curl, openssl, gpgv (gnupg),
# sha256sum.

set -uo pipefail

REPO_URL="${1:-https://web888.steamedfish.org/apt}"
WARN_DAYS="${2:-14}"
REPO_URL="${REPO_URL%/}"

WORK="$(mktemp -d)"
# shellcheck disable=SC2064 # expand WORK now: the trap must not depend on a
# variable that a later assignment could repoint.
trap "rm -rf '$WORK'" EXIT

fail=0
fail_msg() { printf 'FAIL: %s\n' "$*"; fail=1; }
ok() { printf 'ok:   %s\n' "$*"; }
squash() { tr -s ' \t\n' ' ' | cut -c1-300; }

scheme="${REPO_URL%%://*}"
rest="${REPO_URL#*://}"
hostport="${rest%%/*}"
host="${hostport%%:*}"
port=443
case "$hostport" in
    *:*) port="${hostport##*:}" ;;
esac

printf '== probe: %s (cert warn window: %s days)\n' "$REPO_URL" "$WARN_DAYS"

# --- 1. TLS chain + expiry --------------------------------------------------
if [ "$scheme" = "https" ]; then
    chain="$WORK/leaf.pem"
    if echo | openssl s_client \
            -connect "${host}:${port}" \
            -servername "$host" \
            -verify_return_error \
            -showcerts >"$chain" 2>"$WORK/s_client.err"; then
        ok "TLS chain verifies for ${host}:${port}"
    else
        tls_err="$(grep -m3 -E 'verify error|verify return code' "$WORK/s_client.err" | squash)"
        [ -n "$tls_err" ] || tls_err="$(squash <"$WORK/s_client.err")"
        fail_msg "TLS chain does NOT verify for ${host}:${port}: ${tls_err}"
    fi
    if [ -s "$chain" ]; then
        leaf_subject="$(openssl x509 -in "$chain" -noout -subject 2>/dev/null)"
        leaf_dates="$(openssl x509 -in "$chain" -noout -dates 2>/dev/null | tr '\n' ' ')"
        printf '      %s | %s\n' "$leaf_subject" "$leaf_dates"
        if openssl x509 -in "$chain" -noout -checkend $((WARN_DAYS * 86400)) >/dev/null 2>&1; then
            ok "leaf does not expire within ${WARN_DAYS} days"
        else
            fail_msg "leaf expires within ${WARN_DAYS} days (${leaf_dates# }); re-provision now — github-ci-apt-repo.md §2.3"
        fi
    else
        fail_msg "no certificate presented by ${host}:${port}"
    fi
else
    printf 'warn: %s is not https — TLS check skipped\n' "$REPO_URL"
fi

# --- 2. InRelease signature -------------------------------------------------
# -q first: ignore ~/.curlrc, so a local "insecure" preference can never make a
# probe pass that CI (or a device) would fail.
fetch() { curl -q -fsS --max-time 60 --retry 2 --retry-connrefused -o "$2" "$1"; }

if fetch "$REPO_URL/InRelease" "$WORK/InRelease"; then
    ok "InRelease fetched ($(wc -c <"$WORK/InRelease" | tr -d ' ') bytes)"
else
    fail_msg "cannot fetch $REPO_URL/InRelease"
fi

if fetch "$REPO_URL/pubkey.asc" "$WORK/pubkey.asc"; then
    if gpg --batch --quiet --dearmor <"$WORK/pubkey.asc" >"$WORK/keyring.gpg" 2>"$WORK/gpg.err"; then
        ok "pubkey.asc dearmors to a keyring"
    else
        fail_msg "cannot dearmor pubkey.asc: $(squash <"$WORK/gpg.err")"
    fi
else
    fail_msg "cannot fetch $REPO_URL/pubkey.asc"
fi

if [ -s "$WORK/InRelease" ] && [ -s "$WORK/keyring.gpg" ]; then
    if gpgv --keyring "$WORK/keyring.gpg" "$WORK/InRelease" >"$WORK/gpgv.log" 2>&1; then
        ok "InRelease signature verifies against pubkey.asc"
    else
        fail_msg "InRelease signature does NOT verify: $(grep -iE 'bad signature|no signature|can.t check|BADSIG|NO_PUBKEY' "$WORK/gpgv.log" | squash)"
    fi
fi

# --- 3. Packages.gz vs InRelease -------------------------------------------
if [ -s "$WORK/InRelease" ]; then
    want_sha="$(awk '/^SHA256:/{f=1;next} f&&/^[A-Za-z0-9-]+:/{f=0} f&&NF>=3&&$3=="Packages.gz"{print $1}' "$WORK/InRelease")"
    want_size="$(awk '/^SHA256:/{f=1;next} f&&/^[A-Za-z0-9-]+:/{f=0} f&&NF>=3&&$3=="Packages.gz"{print $2}' "$WORK/InRelease")"
    if fetch "$REPO_URL/Packages.gz" "$WORK/Packages.gz"; then
        got_sha="$(sha256sum "$WORK/Packages.gz" | cut -d' ' -f1)"
        got_size="$(wc -c <"$WORK/Packages.gz" | tr -d ' ')"
        if [ -z "$want_sha" ] || [ -z "$want_size" ]; then
            fail_msg "InRelease carries no SHA256 entry for Packages.gz"
        elif [ "$got_sha" = "$want_sha" ] && [ "$got_size" = "$want_size" ]; then
            ok "Packages.gz matches InRelease ($got_size bytes, sha256 ${got_sha:0:16}…)"
        else
            fail_msg "Packages.gz mismatch — InRelease wants ${want_sha:0:16}…/$want_size bytes, got ${got_sha:0:16}…/$got_size bytes (stale index/object pair)"
        fi
    else
        fail_msg "cannot fetch $REPO_URL/Packages.gz"
    fi
fi

if [ "$fail" -ne 0 ]; then
    printf '\nRESULT: UNHEALTHY — %s\n' "$REPO_URL"
    exit 1
fi
printf '\nRESULT: healthy — %s\n' "$REPO_URL"
