#!/usr/bin/env bash
# Check: the smoke-preview job script waits for the preview, then runs verify-app.sh on it, against a local server only.
cd "$(dirname "$0")" || exit 1
tmp=$(mktemp -d)
trap 'kill "$srv" 2>/dev/null; rm -rf "$tmp"' EXIT
export FLOW_LOG=$tmp/flow.log WAIT_PREVIEW_TIMEOUT=2 WAIT_PREVIEW_INTERVAL=1 SMOKE_FILE=$tmp/smoke.txt

# A stand-in preview: every path answers the status in $tmp/status.
echo 200 > "$tmp/status"
python3 -u - "$tmp/status" > "$tmp/srv.log" 2>&1 <<'PY' &
import http.server, sys
status_file = sys.argv[1]
class H(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        code = int(open(status_file).read())
        self.send_response(code); self.end_headers(); self.wfile.write(b"Welcome home")
    def log_message(self, *a): pass
s = http.server.HTTPServer(("127.0.0.1", 0), H)
print("port", s.server_port)
s.serve_forever()
PY
srv=$!
for _ in $(seq 50); do grep -q 'port [0-9]' "$tmp/srv.log" && break; sleep 0.1; done
port=$(grep -o 'port [0-9]*' "$tmp/srv.log" | head -1 | cut -d' ' -f2)
[ -n "$port" ] || { echo "FAIL: local server did not start"; cat "$tmp/srv.log"; exit 1; }
BASE=http://127.0.0.1:$port
echo '/ 200 Welcome' > "$SMOKE_FILE"

# A good preview: the wait ends first, then each smoke line passes.
out=$(./smoke-preview.sh "$BASE"); got=$?
[ "$got" = 0 ] || { echo "FAIL: a good preview must pass, got exit $got"; echo "$out"; exit 1; }
[ "$(grep -n 'Preview answers 200' <<< "$out" | cut -d: -f1)" -lt "$(grep -n '^ok   / 200 Welcome' <<< "$out" | cut -d: -f1)" ] \
  || { echo "FAIL: verify-app.sh must run after wait-preview.sh"; echo "$out"; exit 1; }

# The card's scenario: the preview answers 500 on /, so the job is red and its log names the smoke line.
echo 500 > "$tmp/status"
out=$(./smoke-preview.sh "$BASE"); got=$?
[ "$got" != 0 ] || { echo "FAIL: a preview that answers 500 must fail"; echo "$out"; exit 1; }
grep -qF 'FAIL / 200 Welcome: got HTTP 500' <<< "$out" || { echo "FAIL: the log must name the failed line"; echo "$out"; exit 1; }

# The workflow job runs this script on the PR preview URL, on every PR (not gated by scan-needed.sh).
job=$(sed -n '/^  smoke-preview:/,/^  [a-z]/p' ../.gitea/workflows/preview-scans.yml)
grep -qF 'scripts/smoke-preview.sh "https://${{ github.event.number }}.' <<< "$job" || { echo "FAIL: smoke-preview job must run scripts/smoke-preview.sh on the preview URL"; exit 1; }
! grep -q 'needs:' <<< "$job" || { echo "FAIL: smoke-preview must not wait on the scan rule"; exit 1; }
echo "smoke-preview: all checks passed"
