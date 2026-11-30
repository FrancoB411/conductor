#!/usr/bin/env bash
# Revertible: yes - it restarts the tmux session conductor only, and writes to no production data.
# start.sh - starts or restarts Conductor with one command, `make start` (dendral/conductor#31).
#  1. It reads the harness's session file, ~/.config/dendral/session.env, when the file is there.
#  2. It refuses, and names the variable, when no read token is set. It prints names only, never values.
#  3. It updates the run copy, ~/conductor-run, a clean clone, to origin/master, builds it, and migrates its database,
#     so the StateKeeper finds its card_states table (dendral/conductor#37). Conductor runs in dev, where the app
#     itself runs no migration. The build, each tmux call and Conductor run in the Nix devShell of the run copy, so
#     the run copy's flake.lock picks Elixir, Erlang and tmux, not the caller's PATH or clone (dendral/conductor#39).
#  4. It stops the tmux session conductor only, never the tmux server, so each Engineer session (card-<repo>-<n>)
#     and the harness keep running. It waits until the old Conductor exits, so two Pollers never run at once.
#  5. It starts Conductor in a new tmux session conductor, with the Poller on.
# A refusal, a devShell that does not build, a failed build or a failed migration leaves the running Conductor as it is.
# Env: CONDUCTOR_REPO (default ssh://git@dendral-git/dendral/conductor.git), PORT (default 4010),
#      ENGINEER_FOLDER (default ~/conductor-engineers).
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
if [ -z "${GITEA_REVIEWER_TOKEN:-}${harness_gitea_reviewer_token:-}" ]; then
  echo "start: warning: GITEA_REVIEWER_TOKEN is not set, and $session_file has no harness_gitea_reviewer_token. Conductor cannot merge." >&2
fi

repo=${CONDUCTOR_REPO:-ssh://git@dendral-git/dendral/conductor.git}
run=$HOME/conductor-run
export PORT=${PORT:-4010} ENGINEER_FOLDER=${ENGINEER_FOLDER:-$HOME/conductor-engineers} BOARD_POLLER_ENABLED=true
mkdir -p "$ENGINEER_FOLDER"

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
in_dev() { "${dev[@]}" "$@"; }
(cd "$run" && in_dev bash -c 'mix deps.get && mix compile && mix ecto.migrate')

# A new tmux session gets the env of the tmux server, not of this shell. So the session reads this file first, then
# deletes it. Only the user reads it (umask 077).
names=(PATH HOME PORT ENGINEER_FOLDER BOARD_POLLER_ENABLED)
for name in GITEA_URL GITEA_TOKEN GITEA_REVIEWER_TOKEN harness_gitea_tech_lead_token harness_gitea_reviewer_token; do
  [ -z "${!name:-}" ] || names+=("$name")
done
env_file=$run.env
(umask 077 && declare -px "${names[@]}" > "$env_file")

if in_dev tmux has-session -t =conductor 2>/dev/null; then
  old=$(in_dev tmux list-panes -t =conductor -F '#{pane_pid}')
  in_dev tmux kill-session -t =conductor
  for pid in $old; do
    for _ in $(seq 30); do kill -0 "$pid" 2>/dev/null || break; sleep 0.5; done
    if kill -0 "$pid" 2>/dev/null; then
      echo "start: the old Conductor (process $pid) still runs 15 s after its session stopped. Conductor does not start." >&2
      rm -f "$env_file"
      exit 1
    fi
  done
fi
in_dev tmux new-session -d -s conductor -c "$run" bash -c '. "$0" && rm -f "$0" && exec "$@"' "$env_file" \
  "${dev[@]}" iex -S mix phx.server
echo "start: Conductor runs at $(git -C "$run" rev-parse --short HEAD) of master in the tmux session conductor, port $PORT."
echo "start: to see it, run: tmux attach -t conductor"
