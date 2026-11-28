#!/usr/bin/env bash
# Fills a fresh or scrubbed database so CI and end-to-end checks pass.
# Fails until the app writes it: a seed that silently does nothing hides a broken preview.
set -euo pipefail
echo "scripts/seed.sh: not written yet. Add the rows the PR checks need." >&2
exit 1
