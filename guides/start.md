# Start Conductor

## Purpose and Goals

> "Gitea is a githost, just a default." (the Owner, 2026-12-09)

This guide contains each step to start Conductor on your machine, and describes what `conductor start` does. Each step names
the default tools, Gitea and Claude Code, and works with others too. The
[decision log](../docs/decisions/README.md) tells why the start works as it does: see its topics "The start command",
"The start at boot" and "Conductor's settings".

## What you need

- Linux with systemd, and git.
- [Nix](https://nixos.org/download) with flakes. Nix gives Elixir, Erlang and tmux: the versions that `flake.lock` pins.
- A Git host with a project that holds the Board. The default Git host is Gitea.
- A Linux user that runs Conductor, the Conductor user, and an account with sudo for the one-time setup.
- An AI coding tool, installed and logged in as the Conductor user. The default tool is Claude Code.

## The steps

1. As the Conductor user, clone the repo, and go into the clone.
2. As the Conductor user, copy the settings file to the Conductor home, `~/conductor`:

   ```sh
   mkdir -p ~/conductor && cp .env.example ~/conductor/.env
   ```

3. Fill in the required values in `~/conductor/.env`: your Linux user, the Git host URL, organization and project, a
   token of the Git host, and the base that Engineers clone repos from. Each line of `.env.example` tells what its
   value is. When the AI coding tool is not `claude` on `PATH`, set `AI_TOOL_PROGRAM` to the full path of its program.
4. As the account with sudo, in the clone of step 1, run the one-time setup once. It installs the unit `conductor` of
   systemd, the command `conductor`, and the root-owned copy of the root step
   ([Security and Policy](architecture/security-and-policy.md)). It deletes the old user unit of the start at boot,
   so only the unit `conductor` starts Conductor. It builds the tools of Conductor's `flake.nix`, and pins them: Podman,
   tmux, VictoriaMetrics and node_exporter. When a build fails, the setup stops with an error. The Owner types no
   Podman path. The Conductor user must be able to read the clone:

   ```sh
   sudo scripts/setup-session-helper.sh on <conductor user>
   ```

5. Start Conductor, from any folder and any account:

   ```sh
   conductor start
   ```

   The first start builds Conductor, which takes a few minutes. The command then waits until a copy works. It ends with
   the copy that works, or with an error and the last lines of the server log.

## What `conductor start` does

`conductor start` starts the unit `conductor` of systemd, and systemd starts it at each boot. The unit runs Conductor
as the Conductor user. It builds Conductor and starts it in the `tmux` session `conductor`, with the Poller on. The log
of the server is `~/conductor/server-blue.log`, or `~/conductor/server-green.log` after a Deploy to Green
([UI and Operations, section 4](architecture/ui-and-operations.md#4-blue-and-green-deploys-and-rollback)).

- Before each start, the root step runs as root. It installs each part of the Card users' setup that is missing: the
  group, the helper, the tool pins, the sudo rule and the command. So a script that deleted the sudo rule stops no
  Engineer after the next start. When a garbage collection deleted a pinned tool, the root step builds it again.
  When that build fails, the start fails. Then `conductor status` shows the error.
- The setup compares the root copy with the newest copy. (kept by `test/conductor/setup_session_helper_test.exs`)
  The newest copy is Blue or Green: the one that passed its smoke test last. When a file differs, the root step warns,
  and names the file and the copy. Then run the one-time setup again.
- The start checks that the program of the AI coding tool runs. When it does not, the start stops, and names
  `AI_TOOL_PROGRAM` and the program. The old Conductor keeps running.
- The start stops and gives the name of each setting that has no value. It also stops when no Nix is on `PATH`.
- When a copy of Conductor works, `conductor start` names it and starts no second copy.
- After the start, `conductor start` waits until the new copy holds the Lock, for at most 2 minutes, and names the copy.
  When the copy ends, or the time is over, it prints the last 20 lines of the server log and exits with 1. It hides each
  secret in these lines.
- The start command ends with 0 only when a copy works. (kept by `test/conductor/conductor_command_test.exs`)
- `conductor stop` stops each copy of Conductor that runs, also right after a Deploy. When a copy still runs after
  60 seconds, the command fails and names the copy. The sessions of the TechLead and of each Engineer keep running.
  (kept by `test/conductor/conductor_command_test.exs` and `test/features/conductor_739_test.exs`)
- `conductor status` names the state of the unit, the copy that works and its commit, the state of the two units of the
  machine metrics, and the pinned tools.
- The one-time setup also starts two units, and systemd starts them at each boot before `conductor`.
  `conductor-node-exporter` reads the memory, swap, disk, processors, load and processes of the machine.
  `conductor-metrics` runs VictoriaMetrics, which keeps 30 days of them. It answers on port 8428 of localhost and of
  the machine's Tailscale address, where another machine sends its own metrics. (checked by review: `guides/start.md`
  names the two units)
- `conductor attach` lists the `tmux` sessions of the Conductor user, and `conductor attach tech-lead` opens the
  session of the TechLead. It uses the pinned tmux: a `tmux` of another version cannot reach the tmux server of
  Conductor. (checked by review: `guides/start.md` names `conductor attach`)
- A `conductor start` that works and `conductor status` end with the line that opens the TechLead:
  `Open the TechLead: conductor attach tech-lead`. (kept by `test/conductor/conductor_command_test.exs`)
- Each session that Conductor starts finds this command `conductor`, not the release's own program of the same name:
  Conductor takes the release's `bin/` out of its PATH at boot. (kept by
  `test/conductor/runtime/deploy/release_path_test.exs`)
- `journalctl -u conductor` shows the output of each start, root step and stop. `conductor start` prints the lines of
  its own start. Your account reads them as a member of the group `adm` or `systemd-journal`.
- On WSL, Windows must start WSL at boot too
  ([UI and Operations, section 4, step 7](architecture/ui-and-operations.md#4-blue-and-green-deploys-and-rollback)).
- The start page is the front door of Conductor: the copy that works answers there. It links to the Progress page, the
  Controls page and the Docs. The unit sets `CONDUCTOR_BROWSER=off`, so the start opens no browser. The start writes
  the address of the start page into the journal instead, and `conductor start` prints it.
- The start reads `~/conductor/.env`, and each copy of Conductor reads it again when it starts. To change a setting,
  edit the file.
- Run Conductor on one machine only. When a second machine also runs the Poller, the two copies start two Engineers for each Card.
