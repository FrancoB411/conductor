# Conductor Runs as a Production Release, and the Standby Migrates Before Its Smoke Test

## Context

On Fri 2026-12-04 at 4:08 PM EST, conductor#83 merged a migration, and no merge after it went live. The standby ran
`MIX_ENV=dev` with `mix phx.server`. The dev endpoint plugs `Phoenix.Ecto.CheckRepoStatus`, which fails each request
while a migration is pending. [ADR 0038](0038-migrate-after-the-hand-over.md) migrated only after the smoke test, so
the smoke test of each such commit failed.

The cause is wider than that plug: the live copy ran the development setup, so any dev-only code (the code reloader,
live reload, the repo status check, the dev routes) reached it. [ADR 0007](0007-temporary-tech-lead-copy-runs-the-poller.md)
ran Conductor in dev "for now". [ADR 0009](0009-start-command.md) item 7 kept dev. [ADR 0018](0018-start-logic-in-a-mix-task.md)
rejected a release because Conductor ran in dev, which is a circular reason. The platform standard is the Phoenix
guide "Deploying with Releases" and `mix release`: production runs a release built with `MIX_ENV=prod`, and
migrates with `bin/<app> eval "<App>.Release.migrate()"`.

## Decision

The Owner approved the design of conductor#188 on Fri 2026-12-04. It replaces item 7 of 0009 (Conductor runs in
`dev`), the alternative "A release for the start" that 0018 rejected, and items 1, 3, 4 and 5 of 0038.

1. **Each copy is a release of `MIX_ENV=prod`.** The Deploy config (`config :conductor, Conductor.Runtime.Deploy`)
   gives the steps: `checkout` (fetch master, check out the commit), `build` (`mix deps.get --only prod`,
   `mix compile`, `mix assets.deploy`, `mix release --overwrite`), `migrate` and `server` (`bin/conductor start`).
   The standby and the start command run the same steps, with `MIX_ENV=prod`.
2. **The standby migrates before its smoke test.** After the build, it runs `bin/conductor eval
   "Conductor.Release.migrate()"` on the one database of both copies, then starts. So the smoke test checks the new
   code on the new schema. The Lock migrates nothing; `Deploy.Migrations` is gone.
3. **Each migration only adds (expand and contract).** The copy that works runs on the new schema while the standby
   builds and tests, and after a failed smoke test. A change that removes or renames needs several Deploys: add, copy,
   switch, then drop. A check in CI that fails an unsafe migration (`excellent_migrations`) follows in its own step,
   after the Owner approves the package.
4. **`config/runtime.exs` holds the settings of a copy.** Its `:prod` block reads each setting that a copy needs from
   the env: DATABASE_PATH, SECRET_KEY_BASE, PORT, ENGINEER_FOLDER and the read token by its env name. A missing one
   stops the start with its name. A copy serves on 127.0.0.1 over HTTP.
5. **The start command makes the secret key once.** With no SECRET_KEY_BASE in the env, `make start` reads
   `~/conductor/secret-key-base`, and makes it, mode 600, on the first start. A Deploy hands the key on in the env.
6. **The start command builds before it stops.** `make start` builds the release first, so a commit that does not
   build leaves the old Conductor running. It migrates after the old session stops.

## Consequences

- No dev-only code runs in the live copy. A pending migration never blocks a smoke test.
- A failed smoke test leaves its migration in the database. The copy that works keeps working, because the migration
  only adds. This is the departure from 0038, item 3 of its Consequences.
- The first Deploy of this decision needs one start by hand: the copy that runs deploys with its old dev steps.
- The blue and green copies on one workstation with one SQLite file ([ADR 0028](0028-blue-green-deploy.md)) stay.
  SQLite has no concurrent index build, so the later migration check runs with its SQLite rules only.
- The release migrates at its own start too (the `Ecto.Migrator` child of the app, when `RELEASE_NAME` is set). After
  the `migrate` step it finds nothing new to run.
