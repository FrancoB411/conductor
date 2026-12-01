#!/usr/bin/env bash
# Revertible: yes - it restarts the tmux session conductor only, and writes to no production data.
# start.sh - the bootstrap of `make start` (dendral/conductor#31, #39, #43). The start logic is Elixir code: the Mix task
# conductor.start (lib/conductor/start.ex, ADR 0017). This script does only what must come before that code runs:
#  1. It reads the harness's session file, ~/.config/dendral/session.env, when the file is there. The file uses Bash
#     quoting, so a shell reads it.
#  2. It refuses, and names the variable, when no read token is set. It prints names only, never values. A refusal
#     runs no git, nix or mix.
#  3. It updates the run copy, ~/conductor-run, a clean clone, to origin/master.
#  4. It enters the Nix devShell of the run copy, so the run copy's flake.lock picks Elixir, Erlang and tmux, not the
#     caller's PATH or clone (dendral/conductor#39). With no nix, it warns once and uses the tools of PATH.
#  5. It runs `mix deps.get && mix conductor.start` there. Mix compiles the run copy first, so a run copy that does not
#     compile leaves the running Conductor as it is. The task migrates, stops the session conductor only, and starts
#     the new one.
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
run=$HOME/conductor-run
[ -d "$run/.git" ] || git clone --quiet "$repo" "$run"
git -C "$run" remote set-url origin "$repo"
git -C "$run" fetch --quiet origin master
git -C "$run" checkout --quiet --force --detach origin/master
git -C "$run" clean --quiet -fd

# shortcut: PATH fallback with no Nix, removed when every machine that runs Conductor has Nix for every user.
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
