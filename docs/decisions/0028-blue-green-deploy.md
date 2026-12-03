# 0028: Conductor Deploys Each Master Commit on Blue or Green, and Hands Over a `flock` Lock

**Date:** Thu 2026-12-03

**Status:** accepted. It replaces items 2 and 3 of [0009](0009-start-command.md): `make start` no longer runs a clone
`~/conductor-run`, and it starts no copy while a copy holds the lock. Items 1 and 4 to 7 of 0009 stay, except the
port: Blue runs on 4011 (item 7 said 4010). The Owner decided the ports, the folder and the one Card on Wed 2026-12-02
(conductor#40, "Agree"), and that the Shell Adapter is part of this Card on Thu 2026-12-03.

## Context

`dendral/conductor#40`: each merge of Conductor needed `make start` by hand, and `make start` stopped the old copy
before the new copy started. A commit that compiled but crashed stopped Conductor until somebody fixed it by hand.
Only one copy may run the reconcile (ADR 0007, item 2): two reconciles at once start a second Engineer on each Card.

The harness deploys itself this way since harness#119 (`Harness.VersionSwitcher`). The Owner asked for an audit of the
harness code against Conductor's rules before the port: the Boundary rules, idiomatic Elixir and OTP, and the tests.
The audit is in the Card; this record names the choices that changed the design.

## Decision

1. **Two copies, Blue and Green, and one home, `~/conductor`.** The home holds the clone `repo`, its worktrees `blue`
   and `green`, the lock folder `lock/` (mode 700), the database `conductor.db`, and the Deploy files. Blue answers on
   port 4011 and Green on 4012. Port 4010 stays free for the fixed address of a later Card. A copy is a copy when it
   starts with `CONDUCTOR_COPY=blue` or `green`; any other Conductor (the tests, a PR preview, production on Coolify)
   is no copy, takes no lock and deploys nothing.
2. **One lock: the file `~/conductor/lock/conductor.lock`, held with `flock`.** The copy that holds it does the work:
   the StateKeeper, Oban, the board Poller and the check of Deploy start only after the copy takes the lock
   (`Conductor.Runtime.Deploy.Supervisor`). The Repo and the Endpoint start in each copy, so a standby serves its page.
   The copy writes its name and commit into the lock file, so `make start` can name it. The kernel frees the lock when
   the copy exits or crashes. A `flock` that ends while a copy holds the lock stops the Lock and its work. There is no
   lock port: the harness's port only served the watch and the status line, which this Card does not port.
3. **Deploy reads master itself.** The check runs on the Poller every 60 s, in the copy that holds the lock, and reads
   the newest master commit with `git ls-remote` through the Shell Adapter. It decides idle, skip or deploy
   (`Deploy.Decision.decide/2`): a commit in `deploy-failed` is not tried again; a newer commit waits until a running
   Deploy ends. The check reads `deploy-failed` each time, so the Owner deletes the file to try the commit again, for
   example after a failure that was not the commit's fault (a busy database, or Gitea down at the smoke test).
4. **The Deploy job builds, starts and waits, in two parts.** Each part runs under `Task.Supervisor` with
   `async_nolink`; a `:DOWN` is a failed Deploy. The first part fetches and checks out the commit in the free copy,
   runs `mix deps.get`, `mix compile` and `mix ecto.migrate` within 4 minutes, and starts `mix phx.server` there in a
   session of its own (`setsid`). The standby gets the environment of the working copy, with its own copy, commit and
   port; it keeps DATABASE_PATH, so both copies use one database. The check keeps the standby's process id, and the
   second part waits for its smoke test. On any end of the job but a pass (a failure, a crash, or a stop of the work of
   the working copy) the check stops the standby, so a standby never takes the lock later.
5. **The standby smoke tests itself before it may take the lock.** It checks its page and reads the Board through the
   GitHost Adapter, each check on the shared wait, 5 minutes at most, and writes the result to `smoke-<copy>`. It
   waits for the lock only after it passed; a standby that failed exits. With the check every 60 s, the worst case of a
   Deploy is 60 s + 240 s + 300 s = 10 minutes, the Success Criterion of conductor#40.
6. **The hand-over.** When the standby passed and still runs, the working copy stops its work (Oban lets its running
   jobs end in its grace period, 15 s), lets go of the lock file, and exits. The standby takes the lock within a
   second. Oban's Lifeline puts back each job still `executing` after 30 minutes, so the new copy runs a job that the
   hand-over stopped (`config/config.exs`). Only Lifeline runs: no Pruner and no Cron, so ObanUniqueJob keeps every job.
7. **A failed Deploy keeps the working copy.** The working copy stops the standby and writes `deploy-failed`: the
   commit and the first 2,000 characters of the error. The build log of the copy holds all of it, and the log line of
   the working copy names only the commit and the file.
8. **Every OS call of Deploy goes through the new Shell Adapter** (`Conductor.Adapters.Shell`, scripts in
   `priv/adapters/shell/`). Deploy is a boundary of its own, `Conductor.Runtime.Deploy`, with the Adapters and Runtime
   as its deps, so Runtime itself still calls no Adapter. The error text of `git` names no credential of a remote URL.
9. **The shared wait runs each try in the caller.** `Conductor.Runtime.Poller.wait_until/2` ports harness#631, but
   the harness's loop job sends each result to the caller, and Conductor's check `NoMessageToOtherProcess` forbids a
   message to another process. So each try runs in the caller, with a pause between two tries that ends at the limit;
   the wait sends no message and keeps no timer. A check that raises crashes the caller.
10. **`make start` starts no second copy.** When a copy holds the lock, the start command says which copy works at
    which commit, and starts nothing. Else it makes the home (mode 700) and the worktrees, updates Blue to
    `origin/master`, and starts Blue in the `tmux` session `conductor`. The session keeps the name of 0009, so the old
    `~/conductor-run` copy stops on the first start after this change, and the scenarios of conductor#31, #39 and #43
    stay true. On that first start, after the old session stopped, it copies the database of the old run copy,
    `~/conductor-run/conductor_dev.db` (with its `-wal` and `-shm` files), to `~/conductor/conductor.db`, so no Card
    walks from nothing (ADR 0011). A copy that fails starts nothing.
11. **A migration keeps the commit before it working.** The standby migrates the one live database before its smoke
    test, and a failed Deploy keeps the old copy on the new schema. So each migration only expands: it adds a table or a
    column that the old code does not read, and a later commit removes what the new code no longer reads (expand and
    contract, `guides/architecture/changing-code.md`). The build step carries a `shortcut:` tag until conductor#109
    migrates after the hand-over.
12. **Two reads of the OutsideWorld outside a Sensor.** Boundary rule 4 says that only a Sensor reads the
    OutsideWorld. Deploy reads it twice, and changes nothing there: the check reads master (`git ls-remote`), and the
    smoke test reads the Board (`Deploy.Tester`). Neither sends a Fact to the StateKeeper: the smoke test runs before
    the standby starts any work, and both answers decide only which copy runs, never a Card.

## Departures From the Card

- The `tmux` session keeps the name `conductor` (item 10, and Alternatives).
- The shared wait runs each try in the caller (item 9).
- The pure decisions are in `Conductor.Runtime.Deploy.Decision`, not in `Conductor.Runtime.Deploy`: Credo's
  `ModuleDependencies` limit of 10 and `mix_unused` split Deploy into a boundary module and its parts
  (`Deploy.Supervisor`, `Deploy.Lock`, `Deploy.Check`, `Deploy.Standby`, `Deploy.Tester`, `Deploy.Decision`,
  `Deploy.Copy`), and `decide/2` stays public in the module that holds the pure functions.

## Alternatives

- **The working copy runs `make start` when master changes.** Rejected: it stops the old copy first, runs no smoke
  test, and a commit that builds but crashes stops Conductor.
- **Conductor calls the harness to deploy it.** Rejected: the harness is a separate app, and Conductor replaces it.
- **A copy of the harness code.** Rejected by the audit: the harness calls `System.cmd` and `Port.open` outside an
  Adapter, sends messages to other processes, suspends other workers with `:sys.suspend`, keeps options that only tests
  pass, and catches errors that should crash. The port keeps the mechanisms (the `flock` lock, the `setsid` start and
  the process-group stop, the 2,000-character cut, the page check, the build steps) and drops the rest.
- **The session `conductor-blue`** of the Card's plan. Rejected for now: a second session name leaves the old
  session `conductor` running with its Poller on the first start, and changes three earlier scenarios for no gain.

## Consequences

- Each merge to master goes live within about 10 minutes with no step by hand. A commit that does not build or does
  not pass its smoke test never does the work.
- The standby runs with the tools of the working copy's devShell, not those of its own `flake.lock`. A change of the
  Elixir or Erlang version needs `make start` by hand.
- A copy that crashes after it takes the lock is not rolled back yet, and a newer commit does not stop a running
  Deploy. Both are later Cards (conductor#40, Out of Scope).
- A job that runs past Oban's grace period when a hand-over stops Oban stays `executing` until Lifeline puts it back,
  30 minutes later, and the new copy runs it again. The Engineer tested the gap with a job of 2 s and a grace period of
  100 ms (`test/conductor/runtime/deploy/hand_over_jobs_test.exs`): after the stop the job was `executing`, and the
  Lifeline of the new copy put it back and ran it.
- The old run copy `~/conductor-run` and its env file stay on disk until somebody deletes them.
- Deploy writes 5 files in the home, each new on each Deploy: `build-blue.log`, `build-green.log`, `smoke-blue`,
  `smoke-green` and `deploy-failed`. A copy that a Deploy started adds its output to its build log while it runs, so
  that log grows with the uptime of the copy (a `shortcut:` tag in `Deploy.Standby`, until conductor#110 rotates it).
- The first build of a free copy compiles every dependency, and may not end in 4 minutes. Then the Deploy fails, the
  copy keeps what it compiled, and the Owner deletes `deploy-failed`: the next build is short.
- A revert of this change goes back to `~/conductor-run` and its database. What Conductor wrote to
  `~/conductor/conductor.db` since the first start is lost, unless the Owner first stops every copy, deletes the
  `-wal` and `-shm` files of `~/conductor-run/conductor_dev.db` (old ones would corrupt the copied database), and copies
  `~/conductor/conductor.db` with its `-wal` and `-shm` files to `~/conductor-run/conductor_dev.db`.
