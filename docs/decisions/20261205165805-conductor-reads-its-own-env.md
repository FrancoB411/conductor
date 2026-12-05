# Conductor Reads Its Own Settings From `~/conductor/.env`, Named in `.env.example`

**Status:** accepted. The Owner moved card 115 into Build on Sat 2026-12-05 ("yes", to the TechLead: "Do you want
cards 115 and 209 moved into Build?"). It replaces items 4 and 6 of [0009](0009-start-command.md): the start reads no
harness file, and `config/runtime.exs` reads no harness token name.

## Context

Card 115: the Owner's account was code (`config/config.exs`, `config/test.exs`), and so were the Git host, its
organization, the Board and the base of each Engineer's clone. `make start` read the harness's session file,
`~/.config/dendral/session.env`, and `config/runtime.exs` fell back to the harness's token names. So Conductor could not
run without the Dendral platform, and the repo named the Owner. dendral/guides `configuration.md` says that each setting
lives in the environment, `.env.example` names each one, and a secret or an identity has no default in code.

The guide puts `.env` at the repo root. Conductor does not run in the clone where the Owner types `make start`: it runs
in two copies, `~/conductor/blue` and `~/conductor/green` (0028), and a Deploy starts the new copy with no shell of the
Owner.

## Decision

1. **`.env.example` names every setting**, and replaces `config/prod-env.names`. `test/prod_settings_test.exs` checks it
   against `config/`, `lib/` and `scripts/`. A setting with no value is commented out (`# NAME=`), since a shell exports
   an empty `NAME=` as set.
2. **The values live in `~/conductor/.env`**, the Conductor home, mode 700, which holds the database and the lock (0028).
3. **`make start` reads the file**, and refuses, naming each setting, when a setting with no default has no value:
   `GITEA_TOKEN`, `CONDUCTOR_OWNER`, `GITEA_URL`, `GITEA_ORG`, `GITEA_PROJECT`, `ENGINEER_REPO_BASE`.
4. **Each Deploy reads the file again** (`Conductor.Runtime.Deploy.Settings`), and gives its values to the new copy,
   on top of the env of the copy that works. So an edit of the file reaches the next Deploy. The port, the copy, the
   standby commit and the server switch keep the values that the Deploy sets for that copy.
5. **`config/runtime.exs` reads no harness name,** and has no default for a secret or an identity. A release with one
   missing stops, and the error names it. The tests keep stand-ins in `config/test.exs`.
6. **Nix is the one way to get the tools.** `make start` refuses with no `nix` on `PATH`; the fallback to the tools on
   `PATH` is gone (shortcut `sc-035fb29a`).

## Alternatives

- **The release reads the file in its `env.sh`,** before each start and migration. Rejected: it is a new shell script,
  and each new step of Conductor is Elixir (card 227).
- **`.env` at the root of the clone that runs `make start`,** as the guide says. Rejected: a Deploy has no such clone,
  so Green would start with the settings of the old Blue; and the tests, which run `make start` in the working copy,
  would read the Engineer's own `.env`.
- **The Deploy keeps the env of the copy that works, and only `make start` reads the file.** Rejected: an edit of the
  file would reach Conductor only at a hand restart, and the first Deploy after this change would start a copy with no
  `CONDUCTOR_OWNER`.

## Consequences

- On the workstation, the Owner or the TechLead writes `~/conductor/.env` once, before the Deploy of this change. The
  values come from the harness's session file (the tokens) and the old code (the Owner, the host, the Board, the repo
  base). With no file, that Deploy fails and the copy that works keeps working.
- Moving Conductor to Coolify moves one file: `~/conductor/.env` becomes `env/conductor.env` of dendral-platform.
- The harness's session file stays for the harness; Conductor never reads it.
