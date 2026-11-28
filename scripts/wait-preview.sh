#!/usr/bin/env bash
# Wait until a PR preview URL answers HTTP 200, so a review request never links a dead preview.
# usage: scripts/wait-preview.sh <preview-url>      (pass "none" when the repo has no preview)
# Exit: 0 preview answers 200, 1 time limit, 3 no preview for this repo, 4 bad usage.
# Polls every WAIT_PREVIEW_INTERVAL seconds (default 15) up to WAIT_PREVIEW_TIMEOUT seconds (default 600).
# Run it with run_in_background after wait-ci.sh exits 0, before any review request.
set -euo pipefail

usage() { echo "usage: $0 <preview-url|none>" >&2; exit 4; }
[ $# -eq 1 ] || usage
URL=$1
INTERVAL=${WAIT_PREVIEW_INTERVAL:-15}
TIMEOUT=${WAIT_PREVIEW_TIMEOUT:-600}
LOG=${FLOW_LOG:-$HOME/.local/state/dendral/flow.log}

log() { mkdir -p "$(dirname "$LOG")" 2>/dev/null && printf '%s wait-preview %s %s\n' "$(date -u +%FT%TZ)" "$URL" "$1" >> "$LOG" 2>/dev/null || true; }
finish() { echo "$2"; log "$2"; exit "$1"; }

[ -n "$URL" ] && [ "$URL" != none ] || finish 3 "no preview for this repo"
[[ "$URL" =~ ^https?://[^[:space:]]+$ ]] || usage

deadline=$((SECONDS + TIMEOUT))
while :; do
  code=$(curl -s -o /dev/null -m 15 -w '%{http_code}' "$URL" 2>/dev/null) || code=000
  [ "$code" != 200 ] || finish 0 "Preview answers 200: $URL"
  [ "$SECONDS" -lt "$deadline" ] || finish 1 "Preview still down after ${TIMEOUT}s (last HTTP $code): $URL"
  sleep "$INTERVAL"
done
