#!/usr/bin/env bash
# Check: install-gitleaks.sh installs a download whose SHA-256 matches the pinned sum, and refuses one that does not,
# with no gitleaks left behind (conductor#124). A file:// tarball stands in for the release, so it needs no network.
cd "$(dirname "$0")" || exit 1
I=$PWD/install-gitleaks.sh
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fail() { echo "FAIL: $*"; echo "$out"; exit 1; }

mkdir -p "$tmp/release" "$tmp/good" "$tmp/bad"
printf '#!/bin/sh\necho stand-in gitleaks\n' > "$tmp/release/gitleaks"
chmod +x "$tmp/release/gitleaks"
tar -czf "$tmp/gitleaks.tar.gz" -C "$tmp/release" gitleaks
right=$(sha256sum "$tmp/gitleaks.tar.gz" | cut -d' ' -f1)
wrong=$(printf '0%.0s' {1..64})
export GITLEAKS_URL=file://$tmp/gitleaks.tar.gz

# The right sum: gitleaks is installed and runs.
out=$("$I" 8.30.1 "$right" "$tmp/good" 2>&1) || fail "the right sum must pass"
[ -x "$tmp/good/gitleaks" ] || fail "the right sum must install gitleaks"
[ "$("$tmp/good/gitleaks")" = "stand-in gitleaks" ] || fail "the installed gitleaks must be the download"

# A wrong sum: exit 1, the output names the checksum, and no gitleaks is written.
out=$("$I" 8.30.1 "$wrong" "$tmp/bad" 2>&1); got=$?
[ "$got" = 1 ] || fail "a wrong sum must exit 1, got $got"
grep -qF 'checksum' <<< "$out" || fail "a wrong sum must name the checksum"
[ ! -e "$tmp/bad/gitleaks" ] || fail "a wrong sum must leave no gitleaks"

# The Secret Scan installs gitleaks through this script with a pinned sum, before its scan step, and PR QA runs this test.
wf=../.gitea/workflows/secret-scan.yml
grep -qE 'run: scripts/install-gitleaks\.sh [0-9.]+ [0-9a-f]{64}' "$wf" || { echo "FAIL: $wf lacks the pinned install"; exit 1; }
grep -qF 'run: scripts/test-install-gitleaks.sh' ../.gitea/workflows/pr-qa.yml || { echo "FAIL: PR QA does not run this test"; exit 1; }

echo "install-gitleaks: all checks passed"
