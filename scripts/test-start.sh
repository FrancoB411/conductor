#!/usr/bin/env bash
# Check: start.sh restarts the tmux session conductor only, and refuses with no read token, naming it and never a
# value. The stand-in tmux and mix (test/fixtures/shell) run in place of the real ones, so no real session stops.
# The scenarios of conductor#31 (test/features/conductor_31_test.exs) test the same command in more depth.
cd "$(dirname "$0")/.." || exit 1
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fail() { echo "FAIL: $*"; echo "$out"; exit 1; }

git init --quiet --bare --initial-branch=master "$tmp/origin.git"
git clone --quiet "$tmp/origin.git" "$tmp/work" 2>/dev/null
git -C "$tmp/work" -c user.name=t -c user.email=t@t commit --quiet --allow-empty -m one
git -C "$tmp/work" push --quiet origin master
mkdir -p "$tmp/home/.config/dendral"

start() { # <lines of the session file>
  printf '%s\n' "$@" > "$tmp/home/.config/dendral/session.env"
  out=$(env -u GITEA_TOKEN -u GITEA_REVIEWER_TOKEN -u harness_gitea_tech_lead_token -u harness_gitea_reviewer_token \
    -u ENGINEER_FOLDER -u PORT HOME="$tmp/home" CONDUCTOR_REPO="$tmp/origin.git" \
    PATH="$PWD/test/fixtures/shell:$PWD/test/fixtures/shell/build:$PATH" \
    FAKE_TMUX_LOG="$tmp/tmux.log" FAKE_TMUX_SESSIONS="$tmp/sessions" FAKE_MIX_LOG="$tmp/mix.log" \
    make --no-print-directory start 2>&1)
}

# A restart stops the session conductor only, and keeps each Engineer session.
printf 'card-conductor-1\nconductor\n' > "$tmp/sessions"
start 'export GITEA_TOKEN=read-x' || fail "make start must pass with a read token"
[ "$(grep -c kill "$tmp/tmux.log")" = 1 ] && grep -qx 'kill-session -t =conductor' "$tmp/tmux.log" ||
  fail "a restart must stop the session conductor only"
[ "$(sort "$tmp/sessions" | tr '\n' ' ')" = "card-conductor-1 conductor " ] || fail "both sessions must run after"

# No read token: no start, the name of the variable, and no token value.
rm "$tmp/tmux.log"
start 'export harness_gitea_reviewer_token=merge-x' && fail "make start must refuse with no read token"
grep -q GITEA_TOKEN <<< "$out" || fail "the refusal must name GITEA_TOKEN"
grep -q merge-x <<< "$out" && fail "the refusal must print no token value"
[ ! -e "$tmp/tmux.log" ] || fail "a refusal must call no tmux"

# PR QA runs this test.
grep -q 'run: scripts/test-start.sh' .gitea/workflows/pr-qa.yml || { out=; fail "pr-qa.yml lacks: run: scripts/test-start.sh"; }

echo "start: all checks passed"
