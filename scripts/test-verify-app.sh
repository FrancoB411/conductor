#!/usr/bin/env bash
# Check: verify-app.sh passes good smoke lines and fails each bad kind, against a local server only.
cd "$(dirname "$0")" || exit 1
V=$PWD/verify-app.sh
tmp=$(mktemp -d)
trap 'kill "$srv" 2>/dev/null; rm -rf "$tmp"' EXIT

mkdir "$tmp/site" && echo '<h1>Welcome home</h1>' > "$tmp/site/index.html"
python3 -u -m http.server 0 --bind 127.0.0.1 --directory "$tmp/site" > "$tmp/srv.log" 2>&1 &
srv=$!
for _ in $(seq 50); do grep -q 'port [0-9]' "$tmp/srv.log" && break; sleep 0.1; done
port=$(grep -o 'port [0-9]*' "$tmp/srv.log" | head -1 | cut -d' ' -f2)
[ -n "$port" ] || { echo "FAIL: local server did not start"; cat "$tmp/srv.log"; exit 1; }
BASE=http://127.0.0.1:$port

want() { # <expected exit> <text the output must hold> <smoke.txt content>
  printf '%b' "$3" > "$tmp/smoke.txt"
  out=$(SMOKE_FILE=$tmp/smoke.txt "$V" "$BASE")
  got=$?
  [ "$got" = "$1" ] || { echo "FAIL: exit $got, expected $1 for: $3"; echo "$out"; exit 1; }
  grep -qF -- "$2" <<< "$out" || { echo "FAIL: output lacks \"$2\" for: $3"; echo "$out"; exit 1; }
}
want 0 'ok   / 200'                 '/ 200\n'
want 0 'ok   / 200 Welcome home'    '# key pages\n\n/ 200 Welcome home\n/missing 404'
want 1 'FAIL /missing 200: got HTTP 404' '/ 200\n/missing 200\n'
want 1 'FAIL / 200 Goodbye: body lacks' '/ 200 Goodbye\n'
want 1 'the smoke list is empty'    '# only a comment\n\n'
want 1 'the smoke list is not filled' 'TODO\n/ 200\n'
want 1 'not <path> <status>'        'home 200\n'
want 2 'FAIL / 500: got HTTP 200'   '/ 500\n/x 200\n'
rm "$tmp/smoke.txt"
out=$(SMOKE_FILE=$tmp/smoke.txt "$V" "$BASE"); [ $? = 1 ] && grep -q 'no smoke list' <<< "$out" || { echo "FAIL: a missing list must fail"; exit 1; }

# The template ships the TODO line, so a new app's smoke test is red until its list is filled.
out=$("$V" "$BASE"); [ $? = 1 ] && grep -q 'not filled' <<< "$out" || { echo "FAIL: the shipped smoke.txt must fail"; exit 1; }

# Writes to production: none. verify-app.sh sends GET only; this test talks to 127.0.0.1 only.
! grep -nE -- 'curl .*(-X|--request|-d |--data|-T |--upload)' "$V" || { echo "FAIL: verify-app.sh must send GET only"; exit 1; }
[[ $BASE == http://127.0.0.1:* ]] || { echo "FAIL: this test must call localhost only"; exit 1; }

# AGENTS.md tells each app about the file, its format and the Dashboard reading it.
for t in 'smoke.txt' '<path> <status> [expected text]' 'Dashboard' 'deployed commit'; do
  grep -qF -- "$t" ../AGENTS.md || { echo "FAIL: AGENTS.md does not name \"$t\""; exit 1; }
done
echo "verify-app: all checks passed"
