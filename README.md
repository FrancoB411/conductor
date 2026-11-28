# conductor

Made from the Gitea template `dendral/app-template` (`make new-app` in `dendral-platform`). Read `AGENTS.md` first.

The `Dockerfile` start command must migrate, then serve: `CMD ["/bin/sh", "-c", "/app/bin/migrate && exec /app/bin/server"]`. Coolify's pre-deployment command runs in the old container, so it never makes the new code's tables. `scripts/check-migrate-on-start.sh` fails PR QA when an app with migrations lacks this.

## A full Phoenix app

This template is a Phoenix 1.8 app (`mix phx.new --database sqlite3`) with Tailwind v4 and daisyUI, Oban on SQLite, Credo, Boundary and Mimic. `mix setup` makes the database and builds the assets. `mix phx.server` starts it on port 4000. `mix precommit` is the one list of checks. `mix docs` builds this README, `AGENTS.md` and `guides/` into `priv/static/docs`.

Gitea fills the repo name in the files listed in `.gitea/template`, and in the paths of those files (`lib/conductor/`). `scripts/check-template-names.sh` checks that list.
