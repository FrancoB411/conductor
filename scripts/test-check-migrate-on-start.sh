#!/usr/bin/env bash
# Check: check-migrate-on-start.sh passes an app that migrates before it serves and fails one that does not.
cd "$(dirname "$0")" || exit 1
C=$PWD/check-migrate-on-start.sh
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
n=0

want() { # <expected exit> <text the output must hold> <app dir: priv/repo/migrations or app/priv/repo/migrations> <Dockerfile content or - for none>
  n=$((n + 1)); local repo=$tmp/$n
  mkdir -p "$repo/$3" && touch "$repo/$3/20261028000000_create_report_clicks.exs"
  [ "$4" = - ] || printf '%b' "$4" > "$repo/${3%priv/repo/migrations}Dockerfile"
  out=$("$C" "$repo"); got=$?
  [ "$got" = "$1" ] || { echo "FAIL: exit $got, expected $1 for: $4"; echo "$out"; exit 1; }
  grep -qF -- "$2" <<< "$out" || { echo "FAIL: output lacks \"$2\" for: $4"; echo "$out"; exit 1; }
}

# No migrations: nothing to run, so it passes (the template itself, or an app without a database).
mkdir "$tmp/none"; out=$("$C" "$tmp/none") || { echo "FAIL: no migrations must pass"; echo "$out"; exit 1; }
mkdir -p "$tmp/fmt/priv/repo/migrations" && touch "$tmp/fmt/priv/repo/migrations/.formatter.exs"
out=$("$C" "$tmp/fmt") || { echo "FAIL: only phx.new's .formatter.exs must pass"; echo "$out"; exit 1; }

# Migrate, then serve: passes (bracewater-app and dendral-dashboard shapes).
want 0 'ok:' priv/repo/migrations 'FROM x\nCMD ["/bin/sh", "-c", "/app/bin/migrate && /app/bin/server"]\n'
want 0 'ok:' app/priv/repo/migrations 'HEALTHCHECK --interval=30s \\\n  CMD curl -fsS http://localhost/ || exit 1\nCMD ["sh", "-c", "/app/bin/migrate && exec /app/bin/dendral_dashboard start"]\n'

# Server only (Assential at f9f3748): fails and names the Dockerfile line and the line to use.
want 1 'Dockerfile:2 starts the server' priv/repo/migrations 'FROM x\nCMD ["/app/bin/server"]\n'
want 1 'Use: CMD ["/bin/sh", "-c", "/app/bin/migrate && exec /app/bin/server"]' priv/repo/migrations 'CMD ["/app/bin/server"]\n'
# Docker runs the last CMD only, so an earlier migrating CMD does not count.
want 1 'starts the server' priv/repo/migrations 'CMD ["sh", "-c", "/app/bin/migrate && /app/bin/server"]\nCMD ["/app/bin/server"]\n'
# Serve first, or serve after a failed migration (;), is not migrate-then-serve.
want 1 'starts the server' priv/repo/migrations 'CMD ["sh", "-c", "/app/bin/server && /app/bin/migrate"]\n'
want 1 'starts the server' priv/repo/migrations 'CMD ["sh", "-c", "/app/bin/migrate; /app/bin/server"]\n'
# A migrating HEALTHCHECK CMD is not the start command.
want 1 'has no CMD' priv/repo/migrations 'HEALTHCHECK \\\n  CMD /app/bin/migrate && /app/bin/server\n'
want 1 'no Dockerfile' priv/repo/migrations -

# PR QA runs this test and the check on the repo itself, and keeps its concurrency block.
wf=../.gitea/workflows/pr-qa.yml
for s in 'run: scripts/test-check-migrate-on-start.sh' 'run: scripts/check-migrate-on-start.sh' '^concurrency:'; do
  grep -qE -- "$s" "$wf" || { echo "FAIL: $wf lacks: $s"; exit 1; }
done

echo "check-migrate-on-start: all checks passed"
