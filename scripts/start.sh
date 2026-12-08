#!/usr/bin/env bash
# Revertible: yes - it restarts the tmux session conductor only, and writes to no production data.
# start.sh - the bootstrap of `make start` (dendral/conductor#31, #39, #40, #43). The start logic is Elixir code: the Mix
# task conductor.start (lib/conductor/start.ex, ADR 0018). This script does only what must come before that code runs:
#  1. It reads Conductor's own settings, the file ~/conductor/.env, when the file is there (conductor#115). The file is
#     a copy of .env.example with the values filled in; a shell reads it, so a value with spaces needs quotes.
#  2. It refuses, and names each setting that has no value, when a setting with no default is missing: the read token,
#     the Owner, the Git host, its Board and the repo base. It prints names only, never values. A refusal runs no git,
#     nix or mix.
#  3. It refuses, and names Nix, when nix is not on PATH: Nix is the one supported way to get Elixir, Erlang and tmux.
#  4. When a copy of Conductor holds the lock, ~/conductor/lock/conductor.lock, it says which copy works at which
#     commit, and starts nothing (dendral/conductor#40): that copy deploys each new master commit itself.
#  5. It makes the Conductor home, ~/conductor: the clone `repo` and its two worktrees, the copies `blue` and `green`.
#     It updates the copy Blue, a clean worktree, to origin/master.
#  6. It enters the Nix devShell of Blue, so its flake.lock picks Elixir, Erlang and tmux, not the caller's PATH or
#     clone (dendral/conductor#39).
#  7. It runs `mix deps.get && mix conductor.start` there, with CONDUCTOR_COPY=blue and the one database of both
#     copies, DATABASE_PATH (~/conductor/conductor.db). Mix compiles Blue first, so a copy that does not compile starts
#     nothing. The task builds the release of Blue (MIX_ENV=prod), stops the tmux session conductor only, migrates
#     with the release, and starts the release in a new session (dendral/conductor#188). When Conductor answers, the
#     task opens the start page in the browser (Conductor.Start.Browser, conductor#363).
# Env: the names of .env.example. CONDUCTOR_REPO (default: the origin of the clone that runs make start).
set -euo pipefail

home=$HOME/conductor
settings=$home/.env
if [ -f "$settings" ]; then
  set -a
  # shellcheck source=/dev/null
  . "$settings"
  set +a
fi

missing=()
for name in GITEA_TOKEN CONDUCTOR_OWNER GITEA_URL GITEA_ORG GITEA_PROJECT ENGINEER_REPO_BASE; do
  [ -n "${!name:-}" ] || missing+=("$name")
done
if [ "${#missing[@]}" -gt 0 ]; then
  echo "start: ${missing[*]} not set. Copy .env.example to $settings and fill in each value. Conductor does not start." >&2
  exit 1
fi

repo=${CONDUCTOR_REPO:-$(git -C "$(dirname "$0")" remote get-url origin)}
lock=$home/lock/conductor.lock
# The home holds the database and the state files: only Conductor's own user opens it (boundary.md, rule 10).
mkdir -p "$home/lock"
chmod 700 "$home" "$home/lock"
if [ -e "$lock" ] && ! flock -n "$lock" true; then
  read -r copy commit < "$lock" || true
  echo "start: $copy works at commit ${commit:0:7} and deploys each new master commit itself. make start starts no second copy."
  exit 0
fi

if ! command -v nix > /dev/null; then
  echo "start: nix is not on PATH. Conductor takes Elixir, Erlang and tmux from the Nix devShell of flake.nix only: install Nix (https://nixos.org/download) and run make start again. Conductor does not start." >&2
  exit 1
fi

[ -d "$home/repo/.git" ] || git clone --quiet "$repo" "$home/repo"
git -C "$home/repo" remote set-url origin "$repo"
git -C "$home/repo" fetch --quiet origin master
for copy in blue green; do
  [ -e "$home/$copy/.git" ] || git -C "$home/repo" worktree add --quiet --detach "$home/$copy" origin/master
done
run=$home/blue
git -C "$run" checkout --quiet --force --detach origin/master
git -C "$run" clean --quiet -fd
export CONDUCTOR_COPY=blue
unset CONDUCTOR_STANDBY
export DATABASE_PATH=${DATABASE_PATH:-$home/conductor.db}

dev=(nix --extra-experimental-features 'nix-command flakes' develop "$run" --command)
if ! "${dev[@]}" true; then
  echo "start: the Nix devShell of $run (its flake.lock at origin/master) does not build. Conductor does not start." >&2
  exit 1
fi
cd "$run"
exec "${dev[@]}" bash -c 'mix deps.get && mix conductor.start'
