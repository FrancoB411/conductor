#!/usr/bin/env bash
# Check: check-migrate-on-start.sh passes an app that migrates before it serves and fails one that does not.
cd "$(dirname "$0")" || exit 1
C=$PWD/check-migrate-on-start.sh
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
n=0

want() { # <expected exit> <text the output must hold> <app dir: priv/repo/migrations or app/priv/repo/migrations> <Dockerfile content or - for none> [ENTRYPOINT script text, written at rel/entrypoint.sh of the app]
  n=$((n + 1)); local repo=$tmp/$n
  mkdir -p "$repo/$3" && touch "$repo/$3/20261028000000_create_report_clicks.exs"
  [ "$4" = - ] || printf '%b' "$4" > "$repo/${3%priv/repo/migrations}Dockerfile"
  [ -z "${5-}" ] || { mkdir -p "$repo/${3%priv/repo/migrations}rel"; printf '%b' "$5" > "$repo/${3%priv/repo/migrations}rel/entrypoint.sh"; }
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

# An ENTRYPOINT script (conductor#124): the check reads it through the COPY line whose target is its path.
copy='FROM x\nCOPY rel/entrypoint.sh /app/entrypoint.sh\nENTRYPOINT ["/app/entrypoint.sh"]\n'
want 0 'migrates before it serves' priv/repo/migrations "$copy" '#!/bin/sh\nset -e\n/app/bin/migrate\nexec /app/bin/server\n'
want 0 'migrates before it serves' app/priv/repo/migrations "${copy}CMD [\"/app/bin/server\"]\n" '#!/bin/sh\n/app/bin/migrate && exec "$@"\n'
# A copy into a folder, and a script that hands a migrating CMD the start: pass.
want 0 'through the ENTRYPOINT script' priv/repo/migrations 'FROM x\nCOPY --chmod=755 rel/entrypoint.sh /app/\nENTRYPOINT ["/app/entrypoint.sh"]\nCMD ["sh", "-c", "/app/bin/migrate && exec /app/bin/server"]\n' '#!/bin/sh\nexport HOME=/app\nexec "$@"\n'
# The server only: fails. A script that never runs exec "$@" makes Docker skip the CMD, so a migrating CMD does not count.
want 1 'starts the server without running its migrations' priv/repo/migrations "$copy" '#!/bin/sh\nexec /app/bin/server\n'
want 1 'Docker skips the CMD' priv/repo/migrations "${copy}CMD [\"sh\", \"-c\", \"/app/bin/migrate && exec /app/bin/server\"]\n" '#!/bin/sh\necho ready\n'
# A failed migration that still serves, a server start before the migration, and a CMD that exec "$@" does not serve: fail.
want 1 'serves even when its migration fails' priv/repo/migrations "$copy" '#!/bin/sh\n/app/bin/migrate\nexec /app/bin/server\n'
want 1 'before it runs its migrations' priv/repo/migrations "$copy" '#!/bin/sh\nset -e\n/app/bin/server &\n/app/bin/migrate; wait\n'
want 1 'does not start the server' priv/repo/migrations "${copy}CMD [\"/bin/true\"]\n" '#!/bin/sh\nset -e\n/app/bin/migrate\nexec "$@"\n'
# A script that no COPY line brings from the repo cannot be read: fails and says so.
want 1 'the check cannot read it' priv/repo/migrations 'FROM x\nENTRYPOINT ["/app/entrypoint.sh"]\n'

# PR QA runs this test and the check on the repo itself, and keeps its concurrency block.
wf=../.gitea/workflows/pr-qa.yml
for s in 'run: scripts/test-check-migrate-on-start.sh' 'run: scripts/check-migrate-on-start.sh' '^concurrency:'; do
  grep -qE -- "$s" "$wf" || { echo "FAIL: $wf lacks: $s"; exit 1; }
done

echo "check-migrate-on-start: all checks passed"
