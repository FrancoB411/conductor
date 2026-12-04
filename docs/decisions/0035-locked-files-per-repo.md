# 0035: Each Repo of the Board Names Its Own Locked Files in Config

**Date:** Fri 2026-12-04

**Status:** accepted. The Engineer of conductor#99 made these choices. The Owner checks them at the pull request
review. This record replaces the consequence of ADR 0024 "Until conductor#99, one list of locked files serves every
repo".

## Context

ADR 0024 lets an Engineer change a locked file only when the Card names it at the Owner's move into Build. One list
(`AGENTS.md`, `PHOENIX.md`, `engineering-guidelines.md`) served every repo of the Board. A repo with other files to
protect had no way to name them. The approval code is in `Conductor.Core`, whose functions are pure, so it cannot read
the app's config at run time. Each Card is named `<repo>#<number>`.

## Decision

1. **`config/config.exs` holds a list for each repo.** `Conductor.Core.Approval` takes `locked_files`, a map from the
   repo name to its list, and `app_template_files`, the list of a repo with no entry in the map.
2. **A repo's own list replaces the app template's list.** A repo that needs the app template's files too names them
   in its own list.
3. **The approval code reads both lists at compile time** (`Application.compile_env!`). So it stays a pure function, as
   before. A change of a list needs a new build, and the Deploy of conductor#40 builds each new commit.
4. **A Card names a locked file only by its whole name.** `PHOENIX.md` does not name `X.md`, and `guides/AGENTS.md`
   does not name `AGENTS.md`. Before, any text that held the file name counted, and a short name of a repo's own list
   matched too often.

Rejected:

- **Read config at run time in `Conductor.Core`.** It breaks the rule that Core modules hold only pure functions
  (guides/architecture/modules.md).
- **Pass the lists in from the StateKeeper.** The lists would travel through `Facts`, `Events` and `Approval` for a value
  that changes only with a commit.

## Consequences

- Today no repo has its own list, so every repo uses the app template's list, as before.
- The Owner adds a repo's list with a pull request that changes `config/config.exs`.
