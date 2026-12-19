# Conductor

## What you do

| Level | Link |
|---|---|
| Universal | We build software. |
| Stack | An Elixir and Phoenix app, made from [dendral/app-template](https://git.dendral.net/dendral/app-template). |
| Repo | Conductor: [README.md](README.md) and [ROADMAP.md](ROADMAP.md). |
| Task | An Engineer: its Card, which its first prompt names. The TechLead: its first prompt. |

## When the workstation restarts

Conductor starts by itself at each boot: `make start` installs a systemd user unit that runs `make start` again at the next boot, unless `make boot-off` turned the boot start off. After a restart, run `systemctl --user status conductor` before you run `make start` by hand. While it shows `activating`, the start at boot still builds Conductor and holds no Lock yet, so a second `make start` starts a second copy. See [ui-and-operations.md, section 4, step 7](guides/architecture/ui-and-operations.md#4-blue-and-green-deploys-and-rollback) and [guides/start.md](guides/start.md).

## Why you do it

| Level | Link |
|---|---|
| Universal | [The four goals](https://git.dendral.net/dendral/guides/src/branch/master/goals.md). |
| Repo | [Why Conductor exists](README.md#why-conductor-exists), then the "Purpose and Goals" of each guide in [guides/architecture/](guides/architecture/). |
| Task | The Card's Story. |

## How you do it

| Level | Link |
|---|---|
| Universal | [dendral/guides](https://git.dendral.net/dendral/guides/src/branch/master/README.md): [communication](https://git.dendral.net/dendral/guides/src/branch/master/communication-style-guide.md), [Cards](https://git.dendral.net/dendral/guides/src/branch/master/card-writing-guide.md), [how we work](https://git.dendral.net/dendral/guides/src/branch/master/how-we-work.md), [changing code](https://git.dendral.net/dendral/guides/src/branch/master/changing-code.md), [testing](https://git.dendral.net/dendral/guides/src/branch/master/testing.md), [the decision log](https://git.dendral.net/dendral/guides/src/branch/master/decision-log.md), [the ubiquitous language](https://git.dendral.net/dendral/guides/src/branch/master/ubiquitous-language.md). |
| Stack | The guides of [dendral/app-template](https://git.dendral.net/dendral/app-template): [engineering-guidelines.md](https://git.dendral.net/dendral/app-template/src/branch/master/engineering-guidelines.md) and [PHOENIX.md](PHOENIX.md). |
| Repo | [guides/start.md](guides/start.md), [guides/architecture/](guides/architecture/), [guides/architecture/changing-code.md](guides/architecture/changing-code.md), [guides/ubiquitous-language.md](guides/ubiquitous-language.md), [docs/decisions/README.md](docs/decisions/README.md), [ARCHITECTURE.md](ARCHITECTURE.md), [README.md](README.md), and the docs of each module. |
| Task | The Card's Implementation Plan. |

## Where a new piece of information goes

[dendral/guides, "Where a new piece of information goes"](https://git.dendral.net/dendral/guides/src/branch/master/README.md#where-a-new-piece-of-information-goes).

@PHOENIX.md
