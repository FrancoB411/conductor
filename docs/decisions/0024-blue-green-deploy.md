# 0024: Conductor Deploys Each Master Commit on Blue or Green, and Hands Over a `flock` Lock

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
   (`Deploy.Decision.decide/2`): a commit that failed is tried once; a newer commit waits until a running Deploy ends.
4. **The Deploy job builds, starts and waits.** It runs under `Task.Supervisor` with `async_nolink`; a `:DOWN` is a
   failed Deploy. It fetches and checks out the commit in the free copy, runs `mix deps.get`, `mix compile` and
   `mix ecto.migrate` within 5 minutes, and starts `mix phx.server` there in a session of its own (`setsid`). The
   standby gets the environment of the working copy, with its own copy, commit and port.
5. **The standby smoke tests itself before it may take the lock.** It checks its page and reads the Board through the
   GitHost Adapter, each check on the shared wait, 10 minutes at most, and writes the result to `smoke-<copy>`. It
   waits for the lock only after it passed; a standby that failed exits.
6. **The hand-over.** When the standby passed, the working copy stops its work (Oban lets its running jobs end in its
   grace period), lets go of the lock file, and exits. The standby takes the lock within a second.
7. **A failed Deploy keeps the working copy.** The working copy stops the standby and writes `deploy-failed`: the
   commit and the first 2,000 characters of the error. The build log of the copy holds all of it.
8. **Every OS call of Deploy goes through the new Shell Adapter** (`Conductor.Adapters.Shell`, scripts in
   `priv/adapters/shell/`). Deploy is a boundary of its own, `Conductor.Runtime.Deploy`, with the Adapters and Runtime
   as its deps, so Runtime itself still calls no Adapter.
9. **The shared wait runs each try in the caller.** `Conductor.Runtime.Poller.wait_until/2` ports harness#631, but
   the harness's loop job sends each result to the caller, and Conductor's check `NoMessageToOtherProcess` forbids a
   message to another process. So each try runs in the caller, with a pause between two tries that ends at the limit; the wait sends no
   message and keeps no timer.
10. **`make start` starts no second copy.** When a copy holds the lock, the start command says which copy works at
    which commit, and starts nothing. Else it makes the home and the worktrees, updates Blue to `origin/master`, and
    starts Blue in the `tmux` session `conductor`. The session keeps the name of 0009, so the old `~/conductor-run`
    copy stops on the first start after this change, and the scenarios of conductor#31, #39 and #43 stay true.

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
- A job that runs past Oban's grace period (15 s) when a hand-over stops Oban stays `executing`, because Oban's
  Lifeline plugin is off (`config/config.exs`). The Engineer tested it with a job of 2 s and a grace period of 100 ms:
  after the stop, the job was `executing`; a job of 50 ms in a grace period of 1 s was `completed`. A later Card
  turns Lifeline on.
- The old run copy `~/conductor-run` and its env file stay on disk until somebody deletes them.
- Deploy writes 5 files in the home, each new on each Deploy: `build-blue.log`, `build-green.log`, `smoke-blue`,
  `smoke-green` and `deploy-failed`. A copy that a Deploy started adds its output to its build log while it runs.
