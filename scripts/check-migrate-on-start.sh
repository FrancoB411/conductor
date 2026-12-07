#!/usr/bin/env bash
# Fail when an app has migrations but its container starts the server without running them first.
# Coolify's pre-deployment command runs in the OLD container, so only the new image's CMD can
# migrate the new code's tables (Assential report links answered 500 on 2026-11-02, dendral/Assential#70).
# An ENTRYPOINT script counts too: the check reads its source through the COPY line of the Dockerfile (conductor#124).
# usage: scripts/check-migrate-on-start.sh [repo dir]   (default: the current directory)
# An app in app/ (as dendral-dashboard) is read from app/priv/repo/migrations and app/Dockerfile.
set -uo pipefail
dir=${1:-.}
use='CMD ["/bin/sh", "-c", "/app/bin/migrate && exec /app/bin/server"]'

app=$dir
[ -d "$dir/app/priv/repo/migrations" ] && app=$dir/app
# A migration file is <timestamp>_<name>.exs; the .formatter.exs that phx.new puts there is not one.
# find, not compgen: a bash built with no readline has no compgen, and the check would then pass every app.
if [ -z "$(find "$app/priv/repo/migrations" -maxdepth 1 -name '[0-9]*_*.exs' -print -quit 2>/dev/null)" ]; then
  echo "ok: no migrations in $app/priv/repo/migrations"
  exit 0
fi

df=$app/Dockerfile
[ -f "$df" ] || { echo "FAIL: $app has migrations but no Dockerfile. Its last line must be: $use"; exit 1; }

# Docker runs the last CMD and the last ENTRYPOINT at column 0. An indented CMD continues a HEALTHCHECK, so it does
# not count.
line=$(grep -nE '^CMD[[:space:]]' "$df" | tail -1)
entry=$(grep -nE '^ENTRYPOINT[[:space:]]' "$df" | tail -1)
serve='(bin/server|bin/[A-Za-z0-9_]+ start)'
why="Why: Coolify's pre-deployment command runs bin/migrate in the old container, so the new tables are never made."

# The fault of the last CMD, or nothing when it runs bin/migrate, then && (a failed migration must not serve), then the
# release start. `$1` says what the CMD must do.
cmd_fault() {
  [ -n "$line" ] || { echo "FAIL: $df has no CMD. $1"; return; }
  grep -qE "bin/migrate.*&&.*$serve" <<< "${line#*:}" && return
  echo "FAIL: $df:${line%%:*} starts the server without running its migrations first:"
  echo "  ${line#*:}"
  echo "$1"
}

# With no ENTRYPOINT, Docker runs the CMD.
if [ -z "$entry" ]; then
  fault=$(cmd_fault "Use: $use")
  [ -z "$fault" ] && { echo "ok: $df:$line"; exit 0; }
  printf '%s\n%s\n' "$fault" "$why"
  exit 1
fi

# An ENTRYPOINT that is itself a shell command that migrates, then serves.
if grep -qE "bin/migrate.*&&.*$serve" <<< "${entry#*:}"; then
  echo "ok: $df:$entry"
  exit 0
fi

# An ENTRYPOINT script: its path is the first word of the ENTRYPOINT, and its source in the repo is the source of the
# COPY (or ADD) line whose target is that path, or a folder that holds it.
path=$(sed -E 's/^ENTRYPOINT[[:space:]]+(\[[[:space:]]*"([^"]+)".*|([^[:space:]]+).*)$/\2\3/' <<< "${entry#*:}")
src=$(awk -v p="$path" '
  /^(COPY|ADD)[[:space:]]/ {
    n = 0
    for (i = 2; i <= NF; i++) if ($i !~ /^--/) w[++n] = $i
    if (n != 2 || w[1] ~ /^\[/) next
    base = w[1]; sub(/.*\//, "", base)
    if (w[2] == p || (w[2] ~ /\/$/ && w[2] base == p)) found = w[1]
  }
  END { print found }' "$df")
script=$app/$src
if [ -z "$src" ] || [ ! -f "$script" ]; then
  echo "FAIL: $df:${entry%%:*} starts $path, but no COPY line of $df copies it from the repo, so the check cannot read it."
  echo "Copy the script from the repo (COPY rel/entrypoint.sh $path), or use: $use"
  exit 1
fi

# The script with no comments. The first line that runs bin/migrate, and the first line from it on that starts the
# server: bin/server, bin/<name> start, or exec "$@", which runs the CMD.
body=$(sed -E 's/(^|[[:space:]])#.*$//' "$script")
start='(bin/server|bin/[A-Za-z0-9_]+ start|exec "\$@")'
mig=$(grep -nE 'bin/migrate' <<< "$body" | head -1 | cut -d: -f1)
srv=$(grep -nE "$start" <<< "$body" | awk -F: -v m="${mig:-0}" '$1 >= m { print $1; exit }')
any=$(grep -cE "$start" <<< "$body")
at() { sed -n "${1}p" <<< "$body"; }

if [ "$any" = 0 ]; then
  echo "FAIL: $src, the ENTRYPOINT script of $df, never starts the server and never runs exec \"\$@\","
  echo "so Docker skips the CMD and nothing serves. End the script with: exec /app/bin/server"
  exit 1
fi

# A script with no migration that runs exec "$@" hands the start to the CMD, so the CMD must migrate.
if [ -z "$mig" ]; then
  if grep -qF 'exec "$@"' <<< "$body"; then
    fault=$(cmd_fault "The ENTRYPOINT script $src runs no migration, so the CMD must: $use")
    [ -z "$fault" ] && { echo "ok: $df:$line, through the ENTRYPOINT script $src"; exit 0; }
    printf '%s\n%s\n' "$fault" "$why"
    exit 1
  fi
  echo "FAIL: $src, the ENTRYPOINT script of $df, starts the server without running its migrations first."
  echo "Run /app/bin/migrate before the start, after set -e."
  echo "$why"
  exit 1
fi

if [ -z "$srv" ] || { [ "$srv" = "$mig" ] && ! grep -qE "bin/migrate.*&&.*$start" <<< "$(at "$mig")"; }; then
  echo "FAIL: $src:$mig, the ENTRYPOINT script of $df, starts the server before it runs its migrations."
  echo "$why"
  exit 1
fi

# A failed migration must stop the script: set -e (or #!/bin/sh -e) before it, or && or || exit on its line.
stops=$(head -n "$mig" <<< "$body" | grep -cE '^[[:space:]]*set[[:space:]]+(-[a-z]*e[a-z]*|-o[[:space:]]+errexit)')
grep -qE '^#!.*[[:space:]]-[a-z]*e' "$script" && stops=1
grep -qE 'bin/migrate.*(&&|\|\|[[:space:]]*exit)' <<< "$(at "$mig")" && stops=1
if [ "$stops" = 0 ]; then
  echo "FAIL: $src:$mig, the ENTRYPOINT script of $df, serves even when its migration fails."
  echo "Put set -e before it, or use: /app/bin/migrate && exec /app/bin/server"
  exit 1
fi

# exec "$@" starts the CMD, so the CMD must start the server.
if grep -qF 'exec "$@"' <<< "$(at "$srv")" && ! grep -qE "$serve" <<< "$(at "$srv")"; then
  if [ -z "$line" ] || ! grep -qE "$serve" <<< "${line#*:}"; then
    echo "FAIL: $src runs exec \"\$@\" after its migration, but the CMD of $df does not start the server."
    echo "Use: CMD [\"/app/bin/server\"]"
    exit 1
  fi
fi
echo "ok: $df:$entry runs $src, which migrates before it serves"
exit 0
