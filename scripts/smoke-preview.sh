#!/usr/bin/env bash
# Revertible: yes - read-only: GET requests only.
# smoke-preview.sh - the smoke-preview CI job: wait for the PR preview, then check each line of smoke.txt.
# Usage: scripts/smoke-preview.sh <preview-url>      Exit: the failure count of verify-app.sh, or 1.
# verify-app.sh runs even when the wait times out: a preview that answers 500 on / must still
# get a log that names the failed smoke line, not only a wait timeout.
set -u
[ $# -eq 1 ] || { echo "usage: $0 <preview-url>" >&2; exit 1; }
cd "$(dirname "$0")" || exit 1
./wait-preview.sh "$1" || echo "The preview did not answer 200 in time; checking each smoke line anyway."
./verify-app.sh "$1"
