#!/usr/bin/env bash
# Fails a pull request that adds a decision record (docs/decisions/NNNN-*.md) with a number that the base branch or
# another open pull request holds already, and names that record (conductor#106, ADR 0035). Of two open pull requests
# with one number, the one whose record commit came later fails (the lower pull request number wins a tie), so the
# pull request that took the number first stays green, and the other one fails whichever of the two CI runs last.
# Reads git only; writes nothing but fetched remote refs. Writes to production: none.
# usage: scripts/check-decision-numbers.sh <base-branch> <this-pr-number> [<open-pr-number>...]
#   (exit 0 unique, 1 duplicate, 2 cannot fetch)
set -u
base=${1:?usage: check-decision-numbers.sh <base-branch> <this-pr-number> [<open-pr-number>...]}
this=${2:?usage: check-decision-numbers.sh <base-branch> <this-pr-number> [<open-pr-number>...]}
shift 2
dir=docs/decisions

git fetch -q origin "+refs/heads/$base:refs/remotes/origin/$base" || { echo "cannot fetch origin $base" >&2; exit 2; }

added() { # <commit>: the decision records that the commit adds since it left the base branch
  git diff --name-only --no-renames --diff-filter=A "origin/$base...$1" -- "$dir" | grep -E "^$dir/[0-9]{4}-[^/]*\.md$"
}
number() { basename "$1" | cut -c1-4; }
added_at() { # <commit> <file>: the commit time of the oldest commit since the base branch that adds the file
  git log --no-renames --diff-filter=A --format=%ct "origin/$base..$1" -- "$2" | tail -1
}

mine=$(added HEAD)
[ -n "$mine" ] || { echo "ok: this pull request adds no decision record"; exit 0; }

found=0
for file in $mine; do
  n=$(number "$file")
  for held in $(git ls-tree --name-only "origin/$base" "$dir/" | grep -E "^$dir/$n-"); do
    echo "$file: $base holds $held already; take the next free number" >&2
    found=1
  done
done

for pr in "$@"; do
  [ "$pr" = "$this" ] && continue
  git fetch -q origin "+refs/pull/$pr/head:refs/remotes/pr/$pr" || { echo "cannot fetch pull request #$pr" >&2; exit 2; }
  theirs=$(added "refs/remotes/pr/$pr")
  for file in $mine; do
    n=$(number "$file")
    mine_at=$(added_at HEAD "$file")
    for held in $(grep -E "^$dir/$n-" <<< "$theirs"); do
      their_at=$(added_at "refs/remotes/pr/$pr" "$held")
      if [ "$mine_at" -gt "$their_at" ] || { [ "$mine_at" = "$their_at" ] && [ "$this" -gt "$pr" ]; }; then
        echo "$file: pull request #$pr adds $held already, in an earlier commit; take a number that no open pull request holds" >&2
        found=1
      fi
    done
  done
done

[ "$found" = 0 ] || exit 1
echo "ok: each decision number of this pull request is unique: $(for f in $mine; do number "$f"; done | tr '\n' ' ')"
