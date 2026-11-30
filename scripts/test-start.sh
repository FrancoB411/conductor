#!/usr/bin/env bash
# Check: start.sh restarts the tmux session conductor only, and refuses with no read token, naming it and never a
# value. It builds and runs Conductor in the Nix devShell of the run copy, leaves the old Conductor running when the
# devShell does not build, and warns once with no nix (conductor#39). The stand-in tmux, mix and nix
# (test/fixtures/shell) run in place of the real ones, so no real session stops and no devShell downloads its tools.
# The scenarios of conductor#31 and conductor#39 (test/features/) test the same command in more depth.
# Smoke: with a real nix on PATH, the devShell of flake.nix gives Elixir 1.20 on Erlang/OTP 27.
cd "$(dirname "$0")/.." || exit 1
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fail() { echo "FAIL: $*"; echo "$out"; exit 1; }

git init --quiet --bare --initial-branch=master "$tmp/origin.git"
git clone --quiet "$tmp/origin.git" "$tmp/work" 2>/dev/null
git -C "$tmp/work" -c user.name=t -c user.email=t@t commit --quiet --allow-empty -m one
git -C "$tmp/work" push --quiet origin master
mkdir -p "$tmp/home/.config/dendral"

# A machine with git and the base tools only: no nix, mix or tmux.
mkdir "$tmp/bin"
for p in bash env sh git mkdir seq sleep rm grep mv cat true; do ln -s "$(type -P "$p")" "$tmp/bin/$p"; done
make=$(command -v make)
stand_ins=$PWD/test/fixtures/shell:$PWD/test/fixtures/shell/build
path=$stand_ins:$PWD/test/fixtures/shell/nix:$PATH

start() { # <lines of the session file>
  printf '%s\n' "$@" > "$tmp/home/.config/dendral/session.env"
  out=$(env -u GITEA_TOKEN -u GITEA_REVIEWER_TOKEN -u harness_gitea_tech_lead_token -u harness_gitea_reviewer_token \
    -u ENGINEER_FOLDER -u PORT HOME="$tmp/home" CONDUCTOR_REPO="$tmp/origin.git" PATH="$path" \
    FAKE_TMUX_LOG="$tmp/tmux.log" FAKE_TMUX_SESSIONS="$tmp/sessions" FAKE_MIX_LOG="$tmp/mix.log" \
    FAKE_NIX_LOG="$tmp/nix.log" \
    "$make" --no-print-directory start 2>&1)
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

# With nix, the build and Conductor run in the devShell of the run copy: no mix and no tmux on PATH outside it.
rm -f "$tmp/tmux.log" "$tmp/mix.log"
printf 'conductor\n' > "$tmp/sessions"
path=$PWD/test/fixtures/shell/nix:$tmp/bin FAKE_NIX_SHELL_PATH=$stand_ins start 'export GITEA_TOKEN=read-x' ||
  fail "make start must pass in the devShell"
[ "$(wc -l < "$tmp/mix.log")" = 3 ] || fail "the build must run in the devShell"
grep -q "develop $tmp/home/conductor-run --command iex -S mix phx.server\$" "$tmp/tmux.log" ||
  fail "Conductor must run in the devShell of the run copy"

# A devShell that does not build: an error that names it, and the old Conductor keeps running.
rm -f "$tmp/tmux.log" "$tmp/mix.log"
FAKE_NIX_FAIL=1 start 'export GITEA_TOKEN=read-x' && fail "make start must fail when the devShell does not build"
grep -q devShell <<< "$out" || fail "the error must name the devShell"
[ ! -e "$tmp/mix.log" ] && ! grep -q 'kill-session\|new-session' "$tmp/tmux.log" 2>/dev/null ||
  fail "a devShell that does not build must leave the old Conductor running"

# No nix: the tools of PATH, and one warning that names Nix.
rm -f "$tmp/nix.log"
path=$stand_ins:$tmp/bin start 'export GITEA_TOKEN=read-x' 'export GITEA_REVIEWER_TOKEN=merge-x' ||
  fail "make start must pass with no nix"
[ "$(grep -c warning <<< "$out")" = 1 ] && grep warning <<< "$out" | grep -q Nix || fail "one warning must name Nix"
[ ! -e "$tmp/nix.log" ] || fail "with no nix, make start must call no nix"

# Smoke: the real devShell gives the Elixir and Erlang of the Dockerfile's major line.
if command -v nix > /dev/null; then
  out=$(nix --extra-experimental-features 'nix-command flakes' develop . --command elixir --version 2>&1) ||
    fail "nix develop must build the devShell"
  grep -q '^Elixir 1\.20\.' <<< "$out" && grep -q 'Erlang/OTP 27' <<< "$out" ||
    fail "the devShell must give Elixir 1.20 on Erlang/OTP 27"
else
  echo "start: skipped the devShell smoke check: no nix on PATH"
fi

# PR QA runs this test.
grep -q 'run: scripts/test-start.sh' .gitea/workflows/pr-qa.yml || { out=; fail "pr-qa.yml lacks: run: scripts/test-start.sh"; }

echo "start: all checks passed"
