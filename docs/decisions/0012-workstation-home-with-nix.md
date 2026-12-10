# 0012: The Workstation Is the Home of Conductor and the Harness, and Conductor's Own Nix Flake Pins Its Tools

**Date:** Mon 2026-11-30

**Status:** accepted. [0018](0018-start-logic-in-a-mix-task.md) moves the code of item 4 into the Mix task `conductor.start`; the decision stays. It replaces [0007](0007-temporary-tech-lead-copy-runs-the-poller.md). Item 2 of 0007 stays as item 2 below: one copy only runs the Poller. [Visual baselines come from the Nix-pinned browser](20261210000937-visual-baselines-from-the-nix-pinned-browser.md) changes item 3: the tools of the flake gain Node, Chromium and fonts.

## Context

`dendral/conductor#39`: the Engineers run their tests in parallel, and the workstation is faster than the Owner's laptop. Speed comes first (`ROADMAP.md`, the order rule).

`make start` ([0009](0009-start-command.md)) worked on the laptop only because the TechLead's shell got its `PATH` from the devShell of dendral-platform. The user `dendral-session` has no `nix` of its own, and Conductor had no file that names its tool versions. So a new machine needed hand steps that nobody wrote down.

The harness already starts with one command, `make team` of dendral-platform, and the platform flake already pins its tools.

## Decision

1. **The workstation is the home of Conductor and the harness.** Both run as the user `dendral-session` in the workstation's WSL. The laptop runs neither.
2. **One copy only runs the Poller.** Two copies with the Poller on each start an Engineer on the same Card, because the guard of [0005](0005-engineer-start.md) is a `tmux` session on one machine.
3. **Conductor's own flake pins its tools.** `flake.nix` holds one devShell with Elixir 1.20 on Erlang/OTP 27, `tmux` and `git`. `mkShell` brings the C compiler that `exqlite` needs. `flake.lock` pins `nixpkgs` at the revision of the `nixpkgs-unstable` input of dendral-platform's `flake.lock`, so both flakes use the same Elixir in `/nix/store` and no machine downloads a second copy. Claude Code is not in the flake: `setup-session-user.sh` of dendral-platform installs the version of `controls.txt`.
4. **`make start` builds and runs Conductor in the devShell of the run copy, `~/conductor-run`.** The build, each `tmux` call and `iex -S mix phx.server` run through `nix develop ~/conductor-run --command`. So the `flake.lock` of `origin/master` picks the tools, not the `PATH` or the clone of the caller. The command turns on the Nix features `nix-command` and `flakes` for its own calls, so it needs no Nix setting.
5. **A devShell that does not build leaves the old Conductor running.** `make start` builds the devShell before it stops the session `conductor`, as it builds Conductor before it stops it (0009, item 2). The error names the devShell.
6. **With no `nix` on `PATH`, `make start` warns once and uses `PATH`, as before.** `# shortcut:` in `scripts/start.sh`, removed when every machine that runs Conductor has Nix for every user.
7. **The harness gets no new Nix code.** The platform flake pins its tools, and `make team` starts it. A flake in the harness repo comes only when the move finds a gap that the platform flake does not cover.
8. **Nix on the workstation is a multi-user (daemon) install with flakes on**, so each user runs `nix` and all users share one store. The Owner chose it on Mon 2026-11-30.
9. **The workstation gets new keys.** `setup-session-user.sh` makes them on the workstation, and Terraform registers them, so the Owner can revoke the laptop's keys alone. No key or token file moves between machines. The Owner chose it on Mon 2026-11-30.

## What Moves, and What Stays

- **Moves, as new copies made on the workstation:** the user `dendral-session`, its keys and `~/.config/dendral/session.env` (`setup-session-user.sh`), its Claude Code login, the tunnels (`make tunnels`), the harness (`make team`) and Conductor (`make start`).
- **Stays:** Gitea and production stay on the server. The CI runner already runs on the workstation. Conductor's SQLite database stays on the laptop: the reconcile fills an empty database within 10 s ([0011](0011-facts-in-sqlite.md), item 4).

## The Hand Steps of the Move

The Owner and the TechLead do these steps after the merge of conductor#39. They are not code.

1. The Owner installs Tailscale on the workstation and the laptop, and reaches the workstation's WSL over SSH from another network.
2. The Owner installs a multi-user Nix on the workstation's WSL, with flakes on, so that `dendral-session` runs `nix`.
3. The Owner runs `setup-session-user.sh` on the workstation. The TechLead shows the full `terraform plan` of the new key registrations, and the Owner approves each apply.
4. The Owner logs in Claude Code as `dendral-session` on the workstation.
5. The TechLead waits until no Card is in Build, as the TechLead recommends; the TechLead asks the Owner before the move. A Card in Build has no Engineer session on the workstation, so the workstation's Conductor starts a second Engineer for it. Then the TechLead stops the laptop's session `conductor` and the laptop's harness session, and runs `tmux ls` to prove it.
6. The Owner runs `make team` on the workstation. The TechLead runs `make start` there and records the smoke result on conductor#39.

## Alternatives

- **`nix develop ~/projects/dendral-platform` in `start.sh`.** Rejected: it ties Conductor's tools to the branch that another clone holds, and pulls Podman, Postgres and Terraform into Conductor's start.
- **home-manager for the whole user `dendral-session`.** Rejected: it changes every tool of the account, and it overlaps Dendral-Platform#546, the one-command workstation setup.
- **A copy of the laptop's keys.** Rejected: it moves secrets by hand, and the Owner cannot revoke one machine alone.

## Consequences

- `make start` gives each machine with Nix the same Elixir, Erlang and tmux, from one locked file. A change of tool version is a change of `flake.lock` in a pull request.
- `scripts/test-start.sh` runs the real devShell and checks Elixir 1.20 on Erlang/OTP 27 when `nix` is on `PATH`. CI has no `nix`, so CI skips that check with a message.
- The first `make start` on a machine downloads the devShell's tools. Each later start reuses them.
- Nothing starts Conductor at boot of WSL yet. A later Card adds that.
- Nothing guards against a second Poller on another machine yet, except item 2 and `tmux ls`. A later Card adds a lease.
- The Owner decides what the laptop keeps after the move. The TechLead recommends that the laptop keeps its clones and its user `dendral-session` for a week, with no session running, as the way back, and that a new Card then removes them.
