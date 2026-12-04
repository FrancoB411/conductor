#!/usr/bin/env bash
# Fails a pull request that adds a decision record (docs/decisions/NNNN-*.md) with a number that the base branch or an
# older open pull request holds already, and names that record (conductor#106, ADR 0035). The older pull request keeps
# the number, so two pull requests never both fail on one number.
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
  git diff --name-only --diff-filter=A "origin/$base...$1" -- "$dir" | grep -E "^$dir/[0-9]{4}-[^/]*\.md$"
}
number() { basename "$1" | cut -c1-4; }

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
  [ "$pr" -lt "$this" ] || continue
  git fetch -q origin "+refs/pull/$pr/head:refs/remotes/pr/$pr" || { echo "cannot fetch pull request #$pr" >&2; exit 2; }
  theirs=$(added "refs/remotes/pr/$pr")
  for file in $mine; do
    n=$(number "$file")
    for held in $(grep -E "^$dir/$n-" <<< "$theirs"); do
      echo "$file: pull request #$pr adds $held already; take a number that no open pull request holds" >&2
      found=1
    done
  done
done

[ "$found" = 0 ] || exit 1
echo "ok: each decision number of this pull request is unique: $(for f in $mine; do number "$f"; done | tr '\n' ' ')"
