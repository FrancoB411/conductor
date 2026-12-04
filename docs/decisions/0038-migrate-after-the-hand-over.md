# 0038: The Copy That Takes the Lock Runs the Migrations, Before It Starts Its Work

**Date:** Fri 2026-12-04

**Status:** accepted. It replaces item 11 of [0028](0028-blue-green-deploy.md), and the migrate step of its item 4.
The Engineer of conductor#109 made the choices below the Card's Story. The Owner checks them at the pull request
review.

## Context

In ADR 0028 the build of a standby ran `mix ecto.migrate` on the one database of both copies, before the smoke test.
A standby that failed its smoke test left its migrations in the database, under the copy that works. Only the rule
"a migration only expands" kept that copy working.

## Decision

1. **The Lock migrates.** Right after it takes the lock, `Deploy.Lock` runs `Ecto.Migrator.run/4` (in
   `Deploy.Migrations`) on the migrations in the copy's `priv/repo/migrations`. It starts the work only after they
   pass. The build compiles and migrates nothing.
2. **The old copy has stopped its work.** The hand-over stops the work of the old copy before it lets go of the lock.
   So no Oban job and no StateKeeper of the old copy runs while the schema changes.
3. **The smoke test runs on the old schema.** The standby checks its page and reads the Board before its migrations.
   So the page and the Board read of a commit must not need the tables that the commit adds.
4. **A failed migration stops the copy.** The copy writes the commit and the error to `deploy-failed`, as a failed
   Deploy does. Then it lets go of the lock and exits with code 1. The old copy has already exited, so no copy works.
   No copy reads master then, and `make start` checks out master, so it runs the same migration and fails again. Only
   a fixed commit on master brings Conductor back: the Owner merges the fix, then runs `make start`. This is the case
   of a copy that crashes after the hand-over (0028, Consequences), which RollBack covers later.
5. **Every take migrates.** The first start of Blue, and a copy that takes the lock again after its `flock` ended, run
   the migrations too. With no new migration, the run changes nothing.
6. **The tests name their migrations.** `config :conductor, Conductor.Runtime.Deploy, migrate: [...]` gives options of
   `Ecto.Migrator.run/4`. Production gives none. The tests give the migrations in `test/support/deploy_world/`, and
   the Repo of the shared SQLite file of the Deploy home, outside the sandbox.

## Alternatives

- **The Application's `Ecto.Migrator` child migrates at the start.** Rejected: it runs before the smoke test, as the
  old build step did.
- **The old copy migrates after the smoke test, before it hands over.** Rejected: the work of the old copy still
  runs on the database then.
- **The Application gives the Lock a `migrate` function, as it gives `stop`.** Rejected: the Repo comes from the
  `:ecto_repos` config, so Deploy calls no module of Storage, and the test needs no second path.

## Consequences

- A failed build or smoke test leaves the database as the copy that works knows it.
- A migration still only adds to the database. No old copy runs on the new schema during a Deploy now, but the
  later RollBack starts the old code on it (guides/architecture/changing-code.md).
- A data migration, such as the one of [0027](0027-cancel-old-form-moves-at-deploy.md), runs while no Oban and no
  StateKeeper run.
- The hand-over takes as long as the migrations. A long migration delays the work, not the smoke test.
