#!/usr/bin/env bash
# Decide if the slow preview scans (ZAP, sitespeed) must run for a PR.
# usage: git diff --name-only origin/master...HEAD | scripts/scan-needed.sh
# Prints "run" or "skip". Exit 0 always; the word is the answer.
# Default is run. Skip only when EVERY changed file is on the skip list below
# (docs, tests, scripts, CI files). An unknown path, a new folder or an empty
# list (the diff failed) prints "run". This is how a missed path fails safe.
# A route change always edits a file that is not on the skip list, so the
# default already covers it (dendral/Dendral-Platform#184).
set -euo pipefail

# Files that cannot change what the running app exposes.
# The scan inputs themselves (wait-preview.sh, this script, the scan
# workflow) are NOT on the list: changing them must re-run the scans.
skip_re='^(.*\.md$|docs/|test/|tests/|LICENSE$|\.gitignore$|\.formatter\.exs$|scripts/(seed|test-[^/]*)\.sh$|\.gitea/workflows/(pr-qa|preview-link|secret-scan)\.yml$)'

seen=0
while IFS= read -r f; do
  [ -n "$f" ] || continue
  seen=1
  if ! printf '%s\n' "$f" | grep -qE "$skip_re"; then
    echo run
    exit 0
  fi
done
if [ "$seen" = 0 ]; then echo run; else echo skip; fi
