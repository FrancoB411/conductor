#!/usr/bin/env bash
# Revertible: yes - it restarts the tmux session conductor only, and writes to no production data.
# start.sh - the bootstrap of `make start` (dendral/conductor#31, #39, #40, #43). The start logic is Elixir code: the Mix
# task conductor.start (lib/conductor/start.ex, ADR 0018). This script does only what must come before that code runs:
#  1. It reads the harness's session file, ~/.config/dendral/session.env, when the file is there. The file uses Bash
#     quoting, so a shell reads it.
#  2. It refuses, and names the variable, when no read token is set. It prints names only, never values. A refusal
#     runs no git, nix or mix.
#  3. When a copy of Conductor holds the lock, ~/conductor/lock/conductor.lock, it says which copy works at which
#     commit, and starts nothing (dendral/conductor#40): that copy deploys each new master commit itself.
#  4. It makes the Conductor home, ~/conductor: the clone `repo` and its two worktrees, the copies `blue` and `green`.
#     It updates the copy Blue, a clean worktree, to origin/master.
#  5. It enters the Nix devShell of Blue, so its flake.lock picks Elixir, Erlang and tmux, not the caller's PATH or
#     clone (dendral/conductor#39). With no nix, it warns once and uses the tools of PATH.
#  6. It runs `mix deps.get && mix conductor.start` there, with CONDUCTOR_COPY=blue and the one database of both
#     copies, DATABASE_PATH (~/conductor/conductor.db). Mix compiles Blue first, so a copy that does not compile starts
#     nothing. The task builds the release of Blue (MIX_ENV=prod), stops the tmux session conductor only, migrates
#     with the release, and starts the release in a new session (dendral/conductor#188).
# Env: CONDUCTOR_REPO (default ssh://git@dendral-git/dendral/conductor.git); PORT and ENGINEER_FOLDER reach the task.
set -euo pipefail

session_file=$HOME/.config/dendral/session.env
if [ -f "$session_file" ]; then
  set -a
  # shellcheck source=/dev/null
  . "$session_file"
  set +a
fi

if [ -z "${GITEA_TOKEN:-}${harness_gitea_tech_lead_token:-}" ]; then
  echo "start: GITEA_TOKEN is not set, and $session_file has no harness_gitea_tech_lead_token. Conductor does not start." >&2
  exit 1
fi

repo=${CONDUCTOR_REPO:-ssh://git@dendral-git/dendral/conductor.git}
home=$HOME/conductor
lock=$home/lock/conductor.lock
# The home holds the database and the state files: only Conductor's own user opens it (boundary.md, rule 10).
mkdir -p "$home/lock"
chmod 700 "$home" "$home/lock"
if [ -e "$lock" ] && ! flock -n "$lock" true; then
  read -r copy commit < "$lock" || true
  echo "start: $copy works at commit ${commit:0:7} and deploys each new master commit itself. make start starts no second copy."
  exit 0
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
export DATABASE_PATH=${DATABASE_PATH:-$home/conductor.db}

# shortcut: [sc-035fb29a] PATH fallback with no Nix; the upgrade path is conductor#115
if command -v nix > /dev/null; then
  dev=(nix --extra-experimental-features 'nix-command flakes' develop "$run" --command)
  if ! "${dev[@]}" true; then
    echo "start: the Nix devShell of $run (its flake.lock at origin/master) does not build. Conductor does not start." >&2
    exit 1
  fi
else
  echo "start: warning: nix is not on PATH, so Conductor builds and runs with the mix and tmux of PATH, not the tools that its Nix flake.lock pins." >&2
  dev=()
fi
cd "$run"
exec "${dev[@]}" bash -c 'mix deps.get && mix conductor.start'
