# 0017: The Start Logic of Conductor Is the Mix Task `conductor.start`, and `start.sh` Keeps Only the Bootstrap

**Date:** Tue 2026-12-01

**Status:** accepted. It changes how [0009](0009-start-command.md) (items 2 to 5) and
[0012](0012-workstation-home-with-nix.md) (item 4) are built, not what they decide. `make start` does for the user
what it did before.

## Context

`dendral/conductor#43`: Conductor is an Elixir app, but its start was 83 lines of Bash in `scripts/start.sh`, and its
check, `scripts/test-start.sh`, was 85 more. The wait for the old process, the env file and the order "build before
stop" were hard to test: the scenarios tested them only through stand-in programs. The harness already starts this
way: `scripts/harness-tab.sh` of dendral-platform updates the clone, then runs `mix harness.start`, and
`Harness.VersionSwitcher.Starter` holds all the logic.

The Mix task must run from the run copy, `~/conductor-run`, at origin/master, in the devShell of that copy's
`flake.lock`. So some code must run before any Elixir code runs.

## Decision

1. **The Mix task `conductor.start` holds the start logic, in `Conductor.Start`.** It warns with no merge token, makes
   the Engineer folder, migrates, writes the env file of the new session (mode 600 before any value goes in), stops
   the `tmux` session `conductor` only, waits at most 15 s for each old process (it reads `/proc/<pid>`), and starts the
   new session. Each outside effect is an option that a test replaces, on the pattern of the harness's `Starter`.
2. **The task has `@requirements ["app.config"]` and never `app.start`.** It loads the config only, so it never starts
   Conductor and a second Poller in its own process. Its own env has no `BOARD_POLLER_ENABLED`: only the env file of
   the new session has it.
3. **`scripts/start.sh` keeps only the bootstrap, and the update of the run copy stays in shell (choice A).** It reads
   `~/.config/dendral/session.env`, refuses with no read token, brings the run copy level with origin/master, checks
   the devShell (or warns with no `nix`), and runs `mix deps.get && mix conductor.start` there. The first Elixir code
   that runs is the new version's, in the new version's devShell. Mix compiles the run copy before it runs the task,
   so a run copy that does not compile stops before any `tmux` call.
4. **The read-token refusal stays in shell.** It runs before any git, nix or mix call, so a refusal changes nothing.

## Alternatives

- **The task updates the run copy, then runs itself again (choice B).** Rejected: the first run uses the caller's
  clone and its older `flake.lock`, against 0012 item 4. A fresh caller clone has no build, so the start compiles two
  copies. The second start needs code to pass its state across.
- **A parser of `session.env` in Elixir.** Rejected: the harness's setup writes the file with Bash `%q` quoting, and
  only a shell reads that quoting safely.
- **A release (`mix release`) for the start.** Rejected: Conductor runs in `dev` (0009 item 7).

## Consequences

- An Engineer changes and tests the start in Elixir, with ExUnit, as it changes the rest of Conductor.
- `scripts/test-start.sh` checks the bootstrap only, and runs the real devShell when `nix` is on `PATH`.
- The task's migration runs in the task's own process (`Mix.Task.run("ecto.migrate")`), not in a second `mix` call.
- The run copy compiles once per start, inside `mix conductor.start`, as before in `mix compile`.
