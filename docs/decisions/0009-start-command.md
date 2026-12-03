# 0009: Conductor Starts and Restarts With One Command, `make start`

**Date:** Sun 2026-11-29

**Status:** accepted. [0028](0028-blue-green-deploy.md) replaces items 2 and 3, and the port of item 7: `make start` starts the copy Blue in `~/conductor/blue` on port 4011, and starts nothing while a copy holds the lock. [0018](0018-start-logic-in-a-mix-task.md) moves the code of items 2 to 5 into the Mix task `conductor.start`; the decisions stay. It replaces the hand start of item 1 and the hand folder step of item 3 of [0007](0007-temporary-tech-lead-copy-runs-the-poller.md). The rest of 0007 stays: one copy on the Owner's laptop runs the Poller, for now.

## Context

`dendral/conductor#31`: a WSL restart at about 2:45 PM EST on Sun 2026-11-29 stopped the TechLead's copy of Conductor. The hand start of 0007 has three steps: an `iex` line with the env vars typed in, a folder in a scratchpad that a reset of the TechLead deletes, and `Application.put_env/3` for the Engineer folder. Conductor read only `GITEA_TOKEN` and `GITEA_REVIEWER_TOKEN`, but the harness's session file names the merge token `harness_gitea_reviewer_token`. Each Engineer runs in its own `tmux` session, `card-<repo>-<n>`, and that session outlives Conductor.

## Decision

1. **`make start` runs `scripts/start.sh`.** The command starts Conductor when none runs, and restarts it when one runs.
2. **Conductor runs from its own clean clone, `~/conductor-run`, at `origin/master`.** The command fetches, checks out `origin/master`, removes untracked files, and builds before it stops the old Conductor. A failed build leaves the old Conductor running. A working copy of an Engineer or of the TechLead never runs Conductor.
3. **The command stops the `tmux` session `conductor` only.** It never runs `tmux kill-server`, so each Engineer session and the harness keep running. It waits until the process of the old session exits, at most 15 s, so two Pollers never run at once.
4. **The command reads the harness's session file, `~/.config/dendral/session.env`, and refuses with no read token.** The refusal names `GITEA_TOKEN` and prints no value.
5. **The env vars reach the new session through a file that only the user reads.** A new `tmux` session gets the env of the `tmux` server, not of the shell that runs the command. So the command writes the names it needs to `~/conductor-run.env` (umask 077), and the session reads the file, deletes it, and starts `iex -S mix phx.server`. No token is an argument of a command, so `ps` shows no token. The rejected choice was `tmux new-session -e NAME=value`: it puts each token in the arguments.
6. **`config/runtime.exs` reads the harness's token names when no `GITEA_` token is set.** The read token falls back to `harness_gitea_tech_lead_token`, and the merge token to `harness_gitea_reviewer_token`. `ENGINEER_FOLDER` sets the Engineer folder; the command sets it to `~/conductor-engineers`. With no `ENGINEER_FOLDER`, the folder stays `/var/lib/conductor/engineers` of `config/config.exs`.
7. **Conductor runs in `dev`, with the Poller on and on port 4010**, as the hand start of 0007 did.

## Consequences

- After a laptop or WSL restart, the Owner or the TechLead runs `make start` from any clone of Conductor. No step is typed in `iex`.
- The roadmap step "Conductor and the harness move to the workstation" uses this command.
- A swap of the harness, a swap of the model and a reset of the connections need no new command: a restart of Conductor stops only the session `conductor`.
- Nothing starts Conductor at boot. A later Card adds that, after the move to the workstation.
- The command runs on the laptop only, as the user that runs the Engineers. It has no guard against a second copy on another machine; 0007 item 2 still holds.
