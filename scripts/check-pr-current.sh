#!/usr/bin/env bash
# Fails a PR whose head does not contain its base branch, so the card session sees it before planner does (#369).
# Reads git only; writes nothing but the fetched remote ref. Writes to production: none.
# The same file is scripts/check-pr-current.sh in dendral/Dendral-Platform; change both in one go.
# usage: scripts/check-pr-current.sh <base-branch> [<head-commit>]   (exit 0 current, 1 behind, 2 cannot fetch)
set -u
base=${1:?usage: check-pr-current.sh <base-branch> [<head-commit>]}
head=${2:-HEAD}
git fetch -q origin "+refs/heads/$base:refs/remotes/origin/$base" || { echo "cannot fetch origin $base" >&2; exit 2; }
if git merge-base --is-ancestor "origin/$base" "$head"; then
  echo "this PR contains origin/$base"
  exit 0
fi
echo "this PR is behind $base: merge or rebase $base" >&2
exit 1
