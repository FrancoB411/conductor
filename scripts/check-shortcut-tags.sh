#!/usr/bin/env bash
# The shortcut format check of CI (conductor#119): every shortcut tag of every file that git tracks has an sc- id and
# an upgrade Card. Conductor.ShortcutTags does the reading; this script is the name that CI calls.
# It runs that one file with plain elixir, so it needs no `mix deps.get`, and CI runs it on every pull request.
# With --card <repo>#<n>, it lists each tag whose upgrade Card is that Card (conductor#311), so a Card that marks a
# shortcut sees its tags under their upgrade Card, and the Card that fixes them copies their ids.
# usage: scripts/check-shortcut-tags.sh [--card <repo>#<n>] [git work tree]   (default: the current folder)
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
exec elixir -r "$root/lib/conductor/shortcut_tags.ex" -e '
  {code, lines} =
    case System.argv() do
      ["--card", card | dir] -> Conductor.ShortcutTags.card(List.first(dir, "."), card)
      dir -> Conductor.ShortcutTags.check(List.first(dir, "."))
    end

  Enum.each(lines, &IO.puts/1)
  System.halt(code)
' "$@"
