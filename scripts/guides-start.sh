#!/usr/bin/env bash
# Revertible: yes - reads dendral/guides from Gitea and writes only a local cache dir. Writes to production: none.
# SessionStart hook of Conductor (.claude/settings.json, conductor#55). Fetches the universal guides of dendral/guides
# into a local cache, prints the communication style guide and the card-writing guide, and names the cache dir and
# each other guide. A change merged to dendral/guides reaches the next session that starts here.
# Unreachable dendral/guides: prints one line, then the guides of the last fetch, and exits 0, so the session starts.
# No cache and no fetch: prints one line that names the repo, and exits 0.
# shortcut: [sc-d91dd0e0] one fetch in the start hook; the upgrade path is the full session context (guides, tools,
# task, at each start and clear), conductor#81
#
# Env: GUIDES_REPO (the git URL of dendral/guides), GUIDES_CACHE (the cache dir). Prints no secret values.
set -uo pipefail
REPO=${GUIDES_REPO:-ssh://git@dendral-git/dendral/guides.git}
CACHE=${GUIDES_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/dendral-guides}
PRINT="communication-style-guide.md card-writing-guide.md"

fetch() { # Clones into a new dir, then swaps it in, so a session never reads a half-written cache.
  local new="$CACHE.new.$$"
  rm -rf "$new"
  GIT_TERMINAL_PROMPT=0 timeout 20 git clone --quiet --depth 1 --branch master "$REPO" "$new" 2>/dev/null || {
    rm -rf "$new"
    return 1
  }
  [ ! -d "$CACHE" ] || mv -T "$CACHE" "$CACHE.old.$$" 2>/dev/null
  # Another session that starts at the same time may swap in its copy first: then this one keeps that copy.
  mv -T "$new" "$CACHE" 2>/dev/null || rm -rf "$new"
  rm -rf "$CACHE.old.$$"
}

mkdir -p "$(dirname "$CACHE")" 2>/dev/null
if ! fetch; then
  if [ -d "$CACHE" ]; then
    echo "Not fetched: dendral/guides ($REPO). The guides below come from the last fetch."
  else
    echo "Not read: dendral/guides ($REPO) is not reachable, and no cache exists. Read the guides there."
    exit 0
  fi
fi

echo "Every reply, Card and document follows these two guides of dendral/guides:"
for g in $PRINT; do
  echo
  echo "===== dendral/guides $g ====="
  cat "$CACHE/$g" 2>/dev/null || echo "Not in dendral/guides master: $g."
done
echo
echo "The other guides of dendral/guides, in $CACHE (read each one when your task needs it):"
for g in "$CACHE"/*.md; do
  g=$(basename "$g")
  case " $PRINT " in *" $g "*) ;; *) echo "- $g" ;; esac
done
