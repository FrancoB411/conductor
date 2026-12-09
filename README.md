# Conductor

Leave your agents working. Come back to merged code.

Conductor makes AI coding agents finish the job the way you asked.

## Why Conductor exists

Conductor is a tool for people who direct AI agents.

AI agents do not reliably do what people tell them, in the way people tell
them, to reach the goals that people set. They stop when nobody answers a
dialog. They skip a failed CI run. They forget a decision that you made last
week.

Conductor helps agents finish their tasks as you directed them, and keeps
your own work as free of friction as it can.

## How it works

You write each task as a Card on a Board. When you move a Card into Build,
Conductor starts an agent for it and walks the Card to a merged pull request:

- **It keeps the work moving.** When an agent stalls, Conductor wakes it up,
  gives it context, and puts it back on its next step. The agent stops only
  for the questions that only you can answer.
- **It contains each agent.** Each agent runs as its own Linux user, in its
  own copy of the repo. It cannot touch your files or another agent's work.
- **It controls each command.** Conductor checks each command that an agent
  runs against your allow list, and records it.
- **It remembers your decisions.** A decision log records why you chose what
  you chose, so an agent does not quietly undo it.

## Start

You need Linux, git, [Nix](https://nixos.org/download) with flakes, a git
host with a project Board, and an AI coding tool. The defaults are Gitea and
Claude Code.

1. Clone this repo.
2. Copy `.env.example` to `~/conductor/.env` and fill in the required values.
   Each line says what its value is.
3. Run `make start`.

Conductor opens its start page at http://127.0.0.1:4010. The
[Docs](https://conductor.dendral.net/docs/start.html) give each step in full, with the
one-time setup of the agent users.

## Develop

Conductor is a Phoenix app. `mix setup` makes the database and builds the
assets, `mix phx.server` starts it, and `mix precommit` runs every check.
Read [AGENTS.md](AGENTS.md) before you change the code.

## License

MIT. See [LICENSE](LICENSE).
