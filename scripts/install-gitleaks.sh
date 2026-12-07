#!/usr/bin/env bash
# Install gitleaks only when its download matches the pinned SHA-256 (conductor#124). The Secret Scan pins the sum in
# its workflow, not the checksums file of the same release, so a changed release fails too.
# usage: scripts/install-gitleaks.sh <version> <sha256 of the linux x64 tarball> [target folder]   (default: /usr/local/bin)
# GITLEAKS_URL replaces the release URL, so the test gives a file:// tarball and needs no network.
set -euo pipefail
[ $# -ge 2 ] || { echo "usage: $0 <version> <sha256> [target folder]"; exit 2; }
version=$1
sum=$2
target=${3:-/usr/local/bin}
url=${GITLEAKS_URL:-https://github.com/gitleaks/gitleaks/releases/download/v${version}/gitleaks_${version}_linux_x64.tar.gz}

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
curl -sSfL -o "$tmp/gitleaks.tar.gz" "$url"

if ! (cd "$tmp" && echo "$sum  gitleaks.tar.gz" | sha256sum --check --quiet --status); then
  echo "FAIL: the gitleaks ${version} download does not match its pinned checksum ${sum}:"
  echo "  got $(sha256sum "$tmp/gitleaks.tar.gz" | cut -d' ' -f1) from ${url}"
  echo "No gitleaks is installed."
  exit 1
fi

tar -xzf "$tmp/gitleaks.tar.gz" -C "$tmp" gitleaks
install -m 0755 "$tmp/gitleaks" "$target/gitleaks"
echo "ok: gitleaks ${version} matches its checksum, installed in ${target}"
