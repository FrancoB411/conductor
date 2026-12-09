# conductor

Conductor runs a Board of Cards in Gitea. When the Owner moves a Card into Build, Conductor starts an Engineer, an AI
coding agent, in its own clone and `tmux` session, and walks the Card to a merged pull request. Read `AGENTS.md` first.

## Why Conductor exists

Conductor is a tool for people who direct AI agents.

AI agents do not reliably do what people tell them, in the way people tell them, to reach the goals that people set.

Conductor helps AI agents finish their tasks as people directed them, and keeps the work of the people who use it as free of friction as it can.

## Start

You need git, [Nix](https://nixos.org/download) with flakes, a Gitea server with a project that holds the Board, and
Claude Code, logged in, for the Engineers. Nix gives Elixir, Erlang and tmux: the versions that `flake.lock` pins.

1. Clone this repo, and go into the clone.
2. Copy the settings file to the Conductor home, `~/conductor`:

   ```sh
   mkdir -p ~/conductor && cp .env.example ~/conductor/.env
   ```

3. Fill in the required values in `~/conductor/.env`: your Linux user, the Gitea URL, organization and project, a
   Gitea token, and the base that Engineers clone repos from. Each line of `.env.example` says what its value is.
4. Each Engineer runs as its Card's own Linux user. Install the root helper that makes those users, and its sudo
   rules, once: run `sudo scripts/setup-session-helper.sh on "$USER"` as the Linux user that runs Conductor. It asks
   for your password. A machine where dendral-platform's `make team` installed the same helper skips this step.
5. Start Conductor:

   ```sh
   make start
   ```

`make start` builds Conductor and starts it in the `tmux` session `conductor`, with the Poller on. Its log is
`~/conductor/server-blue.log` (or `server-green.log` after a Deploy to Green). Run the same command to restart Conductor: it stops the session `conductor` only, so each
Engineer session keeps running ([ADR 0009](docs/decisions/0009-start-command.md)).

- `make start` stops with the name of each setting that has no value, and with no Nix on `PATH`.
- `make start` also makes Conductor start at each boot: it installs and enables the systemd user unit
  `conductor.service`, which runs `make start`. Its output is in `journalctl --user -u conductor`.
  When lingering is off for your user, `make start` prints the one step that needs root:
  `sudo loginctl enable-linger <user>`. `make boot-off` turns the boot start off, and `make start` keeps it off;
  `make boot-on` turns it on again. On WSL, Windows must also start WSL at boot: see
  [ui-and-operations.md, section 4, step 7](guides/architecture/ui-and-operations.md#4-blue-and-green-deploys-and-rollback).
- When Conductor answers, `make start` opens its start page, http://127.0.0.1:4010, in your browser: on WSL the
  Windows browser (`wslview` or `explorer.exe`), elsewhere `xdg-open` or `open`. With no browser opener it prints the
  URL. The start page links to the Progress page, the Controls page and the Docs. The start at boot opens no browser.
- Open Conductor at http://127.0.0.1:4010, the front door: the copy that works answers there, Blue or Green.
  `make status` names the copy that works, its port and its commit
  ([ui-and-operations.md, section 4](guides/architecture/ui-and-operations.md#4-blue-and-green-deploys-and-rollback)).
- `make start` reads `~/conductor/.env`, and each copy of Conductor reads it again when it starts. To change a setting,
  edit the file (the [decision log](docs/decisions/README.md), "Conductor's settings").
- Run Conductor on one machine only. If a second machine also runs the Poller, each Card gets a second Engineer.
- To change how Conductor starts, edit `Conductor.Start` (Elixir). Do not edit `scripts/start.sh`: it only does the
  bootstrap ([ADR 0018](docs/decisions/0018-start-logic-in-a-mix-task.md)).

## Develop

Conductor is a Phoenix 1.8 app (`mix phx.new --database sqlite3`) made from the Gitea template `dendral/app-template`,
with Tailwind v4 and daisyUI, Oban on SQLite, Credo, Boundary and Mimic. `mix setup` makes the database and builds the
assets. `mix phx.server` starts it on port 4000. `mix precommit` is the one list of checks. `mix docs` builds this
README, `AGENTS.md` and `guides/` into `priv/static/docs`.
`mix site.build` builds the public site of conductor.dendral.net, the landing page and the Docs, as static files, and
`site/Dockerfile` serves them with nginx.

Gitea fills the repo name in the files listed in `.gitea/template`, and in the paths of those files (`lib/conductor/`).
`scripts/check-template-names.sh` checks that list.

The `Dockerfile` start command must migrate, then serve: `CMD ["/bin/sh", "-c", "/app/bin/migrate && exec /app/bin/server"]`. Coolify's pre-deployment command runs in the old container, so it never makes the new code's tables. An ENTRYPOINT script may migrate instead: `set -e`, then `/app/bin/migrate`, then `exec /app/bin/server` or `exec "$@"` with a `CMD` that starts the server. `scripts/check-migrate-on-start.sh` fails PR QA when an app with migrations does neither.
