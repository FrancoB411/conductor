#!/usr/bin/env bash
# Revertible: yes - read-only: GET requests only.
# verify-app.sh - smoke test: checks the app's key pages listed in smoke.txt (AGENTS.md, "Smoke checks").
# Usage: scripts/verify-app.sh [base-url]     Default: $APP_URL. A PR preview URL works too.
# List: smoke.txt at the repo root, or $SMOKE_FILE. One check per line: <path> <status> [expected text].
# The expected text is the rest of the line and must appear in the body. A line that starts with # is
# a comment; blank lines are skipped. The production Dashboard reads the same file after each deploy.
# Exit code is the number of failed checks (0 = pass). Writes to production: none.
set -u
URL=${1:-${APP_URL:-}}
URL=${URL%/}
LIST=${SMOKE_FILE:-$(dirname "$0")/../smoke.txt}
fail=0
ok()  { echo "ok   $1"; }
bad() { echo "FAIL $1"; fail=$((fail + 1)); }

[ -n "$URL" ] || bad "app URL missing (pass it or set APP_URL)"

# Read the whole list before any request, so an unfilled list fails without a preview.
checks=()
if [ -r "$LIST" ]; then
  while IFS= read -r line || [ -n "$line" ]; do
    line=$(printf '%s' "$line" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')
    case $line in
      '' | '#'*) ;;
      TODO*) bad "$line: the smoke list is not filled ($LIST): list the app's key pages" ;;
      *) checks+=("$line") ;;
    esac
  done < "$LIST"
else
  bad "no smoke list: $LIST"
fi
[ "$fail" -gt 0 ] || [ "${#checks[@]}" -gt 0 ] || bad "the smoke list is empty ($LIST): list the app's key pages"
[ "$fail" = 0 ] || exit "$fail"

body=$(mktemp)
trap 'rm -f "$body"' EXIT
for line in "${checks[@]}"; do
  read -r path status text <<< "$line"
  if [[ ! $path =~ ^/ || ! $status =~ ^[0-9]{3}$ ]]; then
    bad "$line: not <path> <status> [expected text]"
    continue
  fi
  code=$(curl -s -o "$body" -m 10 -w '%{http_code}' "$URL$path" 2>/dev/null) || code=${code:-000}
  if [ "$code" != "$status" ]; then
    bad "$line: got HTTP $code"
  elif [ -n "${text:-}" ] && ! grep -qF -- "$text" "$body"; then
    bad "$line: body lacks \"$text\""
  else
    ok "$line"
  fi
done

# Preview isolation (apps with a database or outbound side effect): run from the platform repo:
#   scripts/check-preview-isolation.sh <app-uuid> [BLANK_KEY ...]

exit "$fail"
