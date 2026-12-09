# Start Conductor

## Purpose and Goals

> "Gitea is a githost, just a default." (the Owner, 2026-12-09)

This guide gives each step to start Conductor on your machine, and tells what `make start` does. Each step names the
default tools, Gitea and Claude Code, and works with others too. The
[decision log](../docs/decisions/README.md) tells why the start works as it does: see its topics "The start command",
"The start at boot" and "Conductor's settings".

## What you need

- Linux and git.
- [Nix](https://nixos.org/download) with flakes. Nix gives Elixir, Erlang and tmux: the versions that `flake.lock` pins.
- A Git host with a project that holds the Board. The default Git host is Gitea.
- An AI coding tool, logged in, for the Engineers. The default tool is Claude Code.

## The steps

1. Clone the repo, and go into the clone.
2. Copy the settings file to the Conductor home, `~/conductor`:

   ```sh
   mkdir -p ~/conductor && cp .env.example ~/conductor/.env
   ```

3. Fill in the required values in `~/conductor/.env`: your Linux user, the Git host URL, organization and project, a
   token of the Git host, and the base that Engineers clone repos from. Each line of `.env.example` tells what its
   value is.
4. Each Engineer runs as its Card's own Linux user. Install the root helper that makes those users, and its sudo
   rules, one time: as the Linux user that runs Conductor, run `sudo scripts/setup-session-helper.sh on "$USER"`. The
   script asks for your password. Skip this step on a machine where a platform setup installed the same helper
   ([Security and Policy](architecture/security-and-policy.md)).
5. Start Conductor:

   ```sh
   make start
   ```

## What `make start` does

`make start` builds Conductor and starts it in the `tmux` session `conductor`, with the Poller on. The log of the
server is `~/conductor/server-blue.log`, or `~/conductor/server-green.log` after a Deploy to Green
([UI and Operations, section 4](architecture/ui-and-operations.md#4-blue-and-green-deploys-and-rollback)). To restart
Conductor, run the same command. It stops the session `conductor` only, so each Engineer session keeps running.

- `make start` stops and gives the name of each setting that has no value. It also stops when no Nix is on `PATH`.
- `make start` makes Conductor start at each boot. It installs and enables the systemd user unit `conductor.service`,
  which runs `make start`. Read its output with `journalctl --user -u conductor`. When lingering is off for your user,
  `make start` prints the one step that needs root: `sudo loginctl enable-linger <user>`. `make boot-off` turns the
  boot start off, and `make start` keeps it off. `make boot-on` turns it on again. On WSL, Windows must start WSL at
  boot too ([UI and Operations, section 4, step 7](architecture/ui-and-operations.md#4-blue-and-green-deploys-and-rollback)).
- When Conductor answers, `make start` opens the start page, http://127.0.0.1:4010, in your browser. On WSL it uses
  the Windows browser (`wslview` or `explorer.exe`), and elsewhere `xdg-open` or `open`. With no browser opener, it
  prints the URL. The start page links to the Progress page, the Controls page and the Docs. The start at boot opens
  no browser.
- Port 4010 is the front door of Conductor: the copy that works answers there. `make status` names the copy that
  works, its port and its commit.
- `make start` reads `~/conductor/.env`, and each copy of Conductor reads it again when it starts. To change a setting,
  edit the file.
- Run Conductor on one machine only. When a second machine also runs the Poller, each Card gets a second Engineer.
