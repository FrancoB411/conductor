#!/usr/bin/env bash
# Check: check-decision-numbers.sh fails a pull request that adds a decision record with a number that master or an
# older open pull request holds already, names that one, and passes a unique number (conductor#106).
# The origin is a local bare repo; its refs/pull/<n>/head stand in for the open pull requests of Gitea.
cd "$(dirname "$0")" || exit 1
C=$PWD/check-decision-numbers.sh
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fail() { echo "FAIL: $*"; echo "$out"; exit 1; }
g() { git -C "$tmp/work" -c user.name=t -c user.email=t@t "$@"; }

git init --quiet --bare --initial-branch=master "$tmp/origin.git"
git clone --quiet "$tmp/origin.git" "$tmp/work" 2>/dev/null
mkdir -p "$tmp/work/docs/decisions"
for f in 0001-record-decisions.md 0023-laws.md README.md; do echo x > "$tmp/work/docs/decisions/$f"; done
g add . && g commit --quiet -m master && g push --quiet origin master

pr() { # <pr number> <decision file>: a branch off master that adds the file, pushed as refs/pull/<n>/head
  g checkout --quiet -B "pr$1" origin/master
  echo "$1" > "$tmp/work/docs/decisions/$2"
  g add . && g commit --quiet -m "pr $1"
  g push --quiet origin "HEAD:refs/pull/$1/head"
}
check() { # <expected exit> <text the output must hold> <args...>: runs the check on the branch checked out now
  local want=$1 text=$2; shift 2
  out=$(cd "$tmp/work" && "$C" "$@" 2>&1); got=$?
  [ "$got" = "$want" ] || fail "exit $got, expected $want for: $*"
  grep -qF -- "$text" <<< "$out" || fail "output lacks \"$text\" for: $*"
}

# Scenario: a number that another open pull request uses already. The second pull request fails and names the first.
pr 7 0024-two-owner-approvals.md
pr 9 0024-decline-auto-mode-setup.md
check 1 'pull request #7 adds docs/decisions/0024-two-owner-approvals.md' master 9 7 9
# The older pull request keeps its number: the younger one with the same number does not fail it.
g checkout --quiet pr7
check 0 'ok' master 7 7 9

# Scenario: a unique number passes, with other open pull requests that hold other numbers.
pr 11 0031-unique.md
check 0 'ok' master 11 7 9 11

# A number that master holds already fails and names the file on master.
pr 12 0023-other-laws.md
check 1 'master holds docs/decisions/0023-laws.md' master 12 7 9 11
# A pull request that adds no decision record passes.
g checkout --quiet -B pr13 origin/master && echo y > "$tmp/work/notes.md" && g add . && g commit --quiet -m none
check 0 'ok' master 13 7 9

# An open pull request that the origin cannot give fails the check: it does not pass by mistake.
g checkout --quiet pr11
check 2 'cannot fetch pull request #5' master 11 5

# A workflow runs the check on every pull request, also a docs-only one, and keeps its concurrency block.
wf=../.gitea/workflows/decision-numbers.yml
for s in 'scripts/check-decision-numbers.sh' '^concurrency:' 'pulls\?state=open'; do
  grep -qE -- "$s" "$wf" || { echo "FAIL: $wf lacks: $s"; exit 1; }
done
grep -q 'Only text changed' "$wf" && { echo "FAIL: $wf must not skip a docs-only pull request"; exit 1; }
grep -q 'run: scripts/test-check-decision-numbers.sh' ../.gitea/workflows/pr-qa.yml || { echo "FAIL: PR QA does not run this test"; exit 1; }

echo "check-decision-numbers: all checks passed"
