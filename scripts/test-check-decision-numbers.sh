#!/usr/bin/env bash
# Check: check-decision-numbers.sh fails a pull request that adds a decision record with a number that master or
# another open pull request holds already, names that one, and passes a unique number (conductor#106). Of two open
# pull requests with one number, the one whose record commit came later fails. open-pull-requests.sh lists the open
# pull requests, and fails when the API does not answer with a JSON list.
# The origin is a local bare repo; its refs/pull/<n>/head stand in for the open pull requests of Gitea. A stand-in
# curl stands in for the Gitea API.
cd "$(dirname "$0")" || exit 1
C=$PWD/check-decision-numbers.sh
O=$PWD/open-pull-requests.sh
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fail() { echo "FAIL: $*"; echo "$out"; exit 1; }
g() { git -C "$tmp/work" -c user.name=t -c user.email=t@t "$@"; }

git init --quiet --bare --initial-branch=master "$tmp/origin.git"
git clone --quiet "$tmp/origin.git" "$tmp/work" 2>/dev/null
mkdir -p "$tmp/work/docs/decisions"
for f in 0001-record-decisions.md 0023-laws.md README.md; do echo x > "$tmp/work/docs/decisions/$f"; done
g add . && g commit --quiet -m master && g push --quiet origin master

pr() { # <pr number> <decision file> <day of the record commit>: a branch off master that adds the file, as refs/pull/<n>/head
  g checkout --quiet -B "pr$1" origin/master
  echo "$1" > "$tmp/work/docs/decisions/$2"
  g add . && GIT_COMMITTER_DATE="2026-12-$3T12:00:00Z" g commit --quiet -m "pr $1"
  g push --quiet origin "HEAD:refs/pull/$1/head"
}
check() { # <expected exit> <text the output must hold> <args...>: runs the check on the branch checked out now
  local want=$1 text=$2; shift 2
  out=$(cd "$tmp/work" && "$C" "$@" 2>&1); got=$?
  [ "$got" = "$want" ] || fail "exit $got, expected $want for: $*"
  grep -qF -- "$text" <<< "$out" || fail "output lacks \"$text\" for: $*"
}

# Scenario: a number that another open pull request uses already. The second pull request fails and names the first.
pr 7 0024-two-owner-approvals.md 01
pr 9 0024-decline-auto-mode-setup.md 02
check 1 'pull request #7 adds docs/decisions/0024-two-owner-approvals.md' master 9 7 9
# The first one keeps its number: the second one with the same number does not fail it.
g checkout --quiet pr7
check 0 'ok' master 7 7 9

# An older pull request that adds its record after a younger one fails; the younger one stays green.
pr 4 0036-late.md 03
pr 8 0036-early.md 02
g checkout --quiet pr4
check 1 'pull request #8 adds docs/decisions/0036-early.md' master 4 4 8
g checkout --quiet pr8
check 0 'ok' master 8 4 8
# Two record commits at the same second: the lower pull request number keeps the number.
pr 5 0037-a.md 02
pr 6 0037-b.md 02
check 1 'pull request #5 adds docs/decisions/0037-a.md' master 6 5 6
g checkout --quiet pr5
check 0 'ok' master 5 5 6

# Scenario: a unique number passes, with other open pull requests that hold other numbers.
pr 11 0031-unique.md 04
check 0 'ok' master 11 7 9 11

# A number that master holds already fails and names the file on master.
pr 12 0023-other-laws.md 04
check 1 'master holds docs/decisions/0023-laws.md' master 12 7 9 11
# A pull request that adds no decision record passes.
g checkout --quiet -B pr13 origin/master && echo y > "$tmp/work/notes.md" && g add . && g commit --quiet -m none
check 0 'ok' master 13 7 9

# An open pull request that the origin cannot give fails the check: it does not pass by mistake.
g checkout --quiet pr11
check 2 'cannot fetch pull request #15' master 11 15

# open-pull-requests.sh: the stand-in curl answers each page from $tmp/api/<page>, or fails when the file is missing.
mkdir -p "$tmp/bin" "$tmp/api"
cat > "$tmp/bin/curl" <<'EOF'
#!/usr/bin/env bash
url=${!#}; page=${url##*page=}
cat "$API_DIR/$page" 2>/dev/null || { echo "curl: (22) The requested URL returned error: 500" >&2; exit 22; }
EOF
chmod +x "$tmp/bin/curl"
api() { # <expected exit> <text the output must hold>
  out=$(PATH="$tmp/bin:$PATH" API_DIR="$tmp/api" GITEA_TOKEN=t "$O" http://gitea/api/v1/repos/o/r 2>&1); got=$?
  [ "$got" = "$1" ] || fail "open-pull-requests.sh: exit $got, expected $1"
  grep -qF -- "$2" <<< "$out" || fail "open-pull-requests.sh: output lacks \"$2\""
}
# Two pages: a full page of 50, then a short one; the script reads both and stops.
seq 1 50 | jq -s 'map({number: .})' > "$tmp/api/1"
echo '[{"number": 120}]' > "$tmp/api/2"
api 0 120
[ "$(wc -l <<< "$out")" = 51 ] || fail "open-pull-requests.sh must print 51 numbers"
# The API fails: the script fails, so the check never runs on an empty list.
rm "$tmp/api/2"
api 1 'cannot read the open pull requests'
# The API answers with no JSON list (an error object): the script fails.
echo '{"message": "token is required"}' > "$tmp/api/1"
api 1 'cannot read the open pull requests'

# A workflow runs this test and the check on every pull request, also a docs-only one, and keeps its concurrency block.
wf=../.gitea/workflows/decision-numbers.yml
for s in 'scripts/open-pull-requests.sh' 'scripts/check-decision-numbers.sh' '^concurrency:' 'shell: bash'; do
  grep -qE -- "$s" "$wf" || { echo "FAIL: $wf lacks: $s"; exit 1; }
done
grep -q 'Only text changed' "$wf" && { echo "FAIL: $wf must not skip a docs-only pull request"; exit 1; }
grep -q 'run: scripts/test-check-decision-numbers.sh' "$wf" || { echo "FAIL: $wf does not run this test"; exit 1; }

echo "check-decision-numbers: all checks passed"
