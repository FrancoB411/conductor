# 0028: Conductor Deploys Each Master Commit on Blue or Green, and Hands Over a `flock` Lock

**Date:** Thu 2026-12-03

**Status:** accepted. It replaces items 2 and 3 of [0009](0009-start-command.md), and the port of item 7. The Owner
decided the ports, the folder and the one Card on Wed 2026-12-02 (conductor#40, "Agree"). The Owner put the Shell
Adapter in this Card on Thu 2026-12-03. [0038](0038-migrate-after-the-hand-over.md) replaces item 11, and the
migrate step of item 4. [The server log decision](20261204153048-server-log-rotates.md) replaces the consequence that
the build log of a running standby grows: the log rotates at 10 MB.

## Context

Each merge needed `make start` by hand. `make start` stopped the old copy before the new copy started. So a commit
that crashed stopped Conductor. Only one copy may run the reconcile (ADR 0007, item 2).

The harness deploys itself this way (harness#119). The Engineer ported its mechanisms after an audit against
Conductor's rules.

## Decision

1. **Two copies, one home.** The home `~/conductor` holds the clone, the worktrees `blue` and `green`, the lock
   folder (mode 700), the database and the Deploy files. Blue uses port 4011. Green uses port 4012. Only a Conductor
   with `CONDUCTOR_COPY` set is a copy. The tests, previews and production are no copy.
2. **One `flock` lock.** Only the copy that holds `~/conductor/lock/conductor.lock` starts the StateKeeper, Oban, the
   Pollers and the Deploy check. The copy writes its name and commit into the file. The kernel frees the lock when the
   copy exits.
3. **The working copy reads master every 60 s** with `git ls-remote`. It skips the commit in `deploy-failed`. The
   Owner deletes that file to try the commit again.
4. **The Deploy job builds and starts the free copy.** It fetches the commit, gets the deps, compiles and migrates,
   within 4 minutes. Then it starts `mix phx.server` with `setsid`. Both copies use one database.
5. **The standby smoke tests itself.** It checks its page and reads the Board, within 5 minutes. Only a standby that
   passed waits for the lock. A Deploy takes 10 minutes at most.
6. **The hand-over.** The working copy stops its work, lets go of the lock and exits. The standby takes the lock
   within a second. Oban's Lifeline puts back a job that the stop left `executing`, after 30 minutes.
7. **A failed Deploy keeps the working copy.** The working copy stops the standby. It writes the commit and the first
   2,000 characters of the error to `deploy-failed`.
8. **The Shell Adapter makes each OS call of Deploy.** Deploy is a boundary of its own, so Runtime still calls no
   Adapter.
9. **The shared wait runs each try in the caller.** The harness's wait sends messages, and Conductor forbids a
   message to another process.
10. **`make start` starts no second copy.** When a copy holds the lock, `make start` names it and starts nothing.
    Else it starts Blue in the `tmux` session `conductor`. On the first start, it copies the old database from
    `~/conductor-run`, so no Card walks from nothing (ADR 0011).
11. **A migration only expands.** The standby migrates the live database before its smoke test. So the old copy must
    work on the new schema. conductor#109 moves the migration after the hand-over.
12. **Deploy reads the OutsideWorld twice outside a Sensor.** The check reads master, and the smoke test reads the
    Board. Neither answer changes a Card. Each answer only picks the copy that runs.

## Departures From the Card

- The `tmux` session keeps the name `conductor`.
- The shared wait runs each try in the caller (item 9).
- The pure decisions live in `Deploy.Decision`, because Credo limits each module to 10 dependencies.

## Alternatives

- **The working copy runs `make start`.** Rejected: it stops the old copy first and runs no smoke test.
- **The harness deploys Conductor.** Rejected: Conductor replaces the harness.
- **A copy of the harness code.** Rejected: it breaks Conductor's Boundary and messaging rules.
- **The session `conductor-blue`.** Rejected: the old session `conductor` would keep its Poller on.

## Consequences

- Each merge goes live within 10 minutes with no step by hand. A commit that fails its build or smoke test never
  does the work.
- A change of the Elixir or Erlang version still needs `make start` by hand.
- No RollBack yet: a copy that crashes after the hand-over stays down.
- A job that runs past Oban's grace period runs again 30 minutes later. A test proves it.
- A Deploy migrates while the working copy's Oban and StateKeeper run. So a data migration, such as the one of
  [0027](0027-cancel-old-form-moves-at-deploy.md), must not assume that they are stopped. The migration of 0027 is safe:
  the first `make start` stops the old copy before it migrates.
- The build log of a running standby grows until conductor#110 rotates it.
- The first build of a free copy can take longer than 4 minutes. The Owner deletes `deploy-failed`, and the next
  build is short.
- To revert, the Owner stops every copy and deletes the old `-wal` and `-shm` files of
  `~/conductor-run/conductor_dev.db`. Then the Owner copies `~/conductor/conductor.db` with its `-wal` and `-shm` files
  back to that path. Else the revert loses what Conductor wrote since the first start.
