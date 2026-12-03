#!/usr/bin/env bash
# Check: the bootstrap of make start (scripts/start.sh, conductor#40, #43). It refuses with no read token, naming it and
# never a value, and runs no mix then. It runs `mix deps.get` and `mix conductor.start` in the Nix devShell of the run
# copy, leaves the old Conductor running when the devShell does not build, and warns once with no nix. The stand-in
# mix and nix (test/fixtures/shell) run in place of the real ones, so no Conductor starts and no devShell downloads
# its tools. The scenarios of conductor#31, #39 and #43 (test/features/) test the start and the Mix task in depth.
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

# A machine with git and the base tools only: no nix and no mix.
mkdir "$tmp/bin"
for p in bash env sh git mkdir chmod flock stat true; do ln -s "$(type -P "$p")" "$tmp/bin/$p"; done
make=$(command -v make)
stand_ins=$PWD/test/fixtures/shell/build
path=$stand_ins:$PWD/test/fixtures/shell/nix:$PATH

start() { # <lines of the session file>
  printf '%s\n' "$@" > "$tmp/home/.config/dendral/session.env"
  rm -f "$tmp/mix.log" "$tmp/nix.log"
  out=$(env -u GITEA_TOKEN -u GITEA_REVIEWER_TOKEN -u harness_gitea_tech_lead_token -u harness_gitea_reviewer_token \
    HOME="$tmp/home" CONDUCTOR_REPO="$tmp/origin.git" PATH="$path" FAKE_MIX_LOG="$tmp/mix.log" \
    FAKE_NIX_LOG="$tmp/nix.log" "$make" --no-print-directory start 2>&1)
}
mix_calls() { cut -d' ' -f2- "$tmp/mix.log" 2>/dev/null | tr '\n' ' '; }

# No read token: no start, the name of the variable, and no token value.
start 'export harness_gitea_reviewer_token=merge-x' && fail "make start must refuse with no read token"
grep -q GITEA_TOKEN <<< "$out" || fail "the refusal must name GITEA_TOKEN"
grep -q merge-x <<< "$out" && fail "the refusal must print no token value"
[ ! -e "$tmp/mix.log" ] && [ ! -e "$tmp/nix.log" ] || fail "a refusal must run no mix and no nix"

# With nix, the Mix task runs in the devShell of the run copy: no mix on PATH outside it.
path=$PWD/test/fixtures/shell/nix:$tmp/bin FAKE_NIX_SHELL_PATH=$stand_ins start 'export GITEA_TOKEN=read-x' ||
  fail "make start must pass in the devShell"
[ "$(mix_calls)" = "deps.get conductor.start " ] || fail "make start must run mix conductor.start in the devShell"
grep -q "develop $tmp/home/conductor/blue --command bash -c mix deps.get && mix conductor.start\$" "$tmp/nix.log" ||
  fail "the Mix task must run in the devShell of the run copy"

# A devShell that does not build: an error that names it, and no Mix task.
FAKE_NIX_FAIL=1 start 'export GITEA_TOKEN=read-x' && fail "make start must fail when the devShell does not build"
grep -q devShell <<< "$out" || fail "the error must name the devShell"
[ ! -e "$tmp/mix.log" ] || fail "a devShell that does not build must run no mix"

# No nix: the mix of PATH, and one warning that names Nix.
path=$stand_ins:$tmp/bin start 'export GITEA_TOKEN=read-x' || fail "make start must pass with no nix"
[ "$(grep -c warning <<< "$out")" = 1 ] && grep warning <<< "$out" | grep -q Nix || fail "one warning must name Nix"
[ "$(mix_calls)" = "deps.get conductor.start " ] || fail "with no nix, make start must run the mix of PATH"
[ ! -e "$tmp/nix.log" ] || fail "with no nix, make start must call no nix"

# conductor#40: the home holds the clone and its two worktrees, and Blue holds origin/master.
master=$(git -C "$tmp/work" rev-parse HEAD)
for copy in blue green; do
  [ "$(git -C "$tmp/home/conductor/$copy" rev-parse HEAD 2>/dev/null)" = "$master" ] ||
    fail "make start must make the worktree $copy at origin/master"
done
[ "$(stat -c %a "$tmp/home/conductor")" = 700 ] || fail "the Conductor home must have mode 700"
[ "$(stat -c %a "$tmp/home/conductor/lock")" = 700 ] || fail "the lock folder must have mode 700"

# conductor#40: while a copy holds the lock, make start names it and starts nothing.
lock=$tmp/home/conductor/lock/conductor.lock
echo "green $master" > "$lock"
flock "$lock" sleep 30 &
holder=$!
for _ in $(seq 50); do flock -n "$lock" true || break; sleep 0.1; done
path=$stand_ins:$tmp/bin start 'export GITEA_TOKEN=read-x' || fail "make start must pass while a copy holds the lock"
kill "$holder"
grep -q "start: green works at commit ${master:0:7}" <<< "$out" || fail "make start must name the copy that holds the lock"
[ ! -e "$tmp/mix.log" ] || fail "make start must build and start nothing while a copy holds the lock"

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
