#!/usr/bin/env bash
# Fail when an app has migrations but its container starts the server without running them first.
# Coolify's pre-deployment command runs in the OLD container, so only the new image's CMD can
# migrate the new code's tables (Assential report links answered 500 on 2026-11-02, dendral/Assential#70).
# usage: scripts/check-migrate-on-start.sh [repo dir]   (default: the current directory)
# An app in app/ (as dendral-dashboard) is read from app/priv/repo/migrations and app/Dockerfile.
set -uo pipefail
dir=${1:-.}
use='CMD ["/bin/sh", "-c", "/app/bin/migrate && exec /app/bin/server"]'

app=$dir
[ -d "$dir/app/priv/repo/migrations" ] && app=$dir/app
# A migration file is <timestamp>_<name>.exs; the .formatter.exs that phx.new puts there is not one.
if ! compgen -G "$app/priv/repo/migrations/[0-9]*_*.exs" > /dev/null; then
  echo "ok: no migrations in $app/priv/repo/migrations"
  exit 0
fi

df=$app/Dockerfile
[ -f "$df" ] || { echo "FAIL: $app has migrations but no Dockerfile. Its last line must be: $use"; exit 1; }

# Docker runs the last CMD at column 0. An indented CMD continues a HEALTHCHECK, so it does not count.
# shortcut: reads CMD only, not an ENTRYPOINT script; an app that migrates from one fails until the check reads it.
line=$(grep -nE '^CMD[[:space:]]' "$df" | tail -1)
[ -n "$line" ] || { echo "FAIL: $df has no CMD. Use: $use"; exit 1; }

# bin/migrate, then && (a failed migration must not serve), then the release start.
if grep -qE 'bin/migrate.*&&.*(bin/server|bin/[A-Za-z0-9_]+ start)' <<< "${line#*:}"; then
  echo "ok: $df:$line"
  exit 0
fi
echo "FAIL: $df:${line%%:*} starts the server without running its migrations first:"
echo "  ${line#*:}"
echo "Use: $use"
echo "Why: Coolify's pre-deployment command runs bin/migrate in the old container, so the new tables are never made."
exit 1
