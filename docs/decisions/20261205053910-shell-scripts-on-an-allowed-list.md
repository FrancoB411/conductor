# A Shell Script Stays Only on the Owner's Allowed List

**Status:** accepted. The Engineer of conductor#227 made these choices. The Owner chose the first list's line for
`rotate-log.sh` (conductor#227, comment 47378). The Owner checks the rest at the pull request review.

## Context

The Owner's rule is Elixir, not shell: "We already have 100 shell scripts. They are unmaintainable." Until this
record, the rule was only written, and no check failed a new shell script. Conductor had 24 of them.

## Decision

1. **One allowed list.** `config/shell-scripts.allowed` holds one line per shell script, with its reason after a `#`.
   Only the Owner adds a line.
2. **The check runs in `mix test`.** `Conductor.ShellScripts` (in `test/support/`) reads the files that git tracks and
   the new files that git does not ignore. The test of conductor#227 runs it on the clone, so `mix precommit` and CI
   run it with no new CI step.
3. **A shell script is a `.sh` file, or a file with the shebang of a shell** (`sh`, `bash`, `dash`, `zsh`, `ksh`,
   `ash`, also through `env`). A stand-in with `#!/usr/bin/env elixir` is no shell script.
4. **The list stays true.** A line with no reason fails the build, and so does a line whose script is gone.
5. **`rotate-log.sh` stays on the list, with a shortcut tag.** The Owner chose it on 2026-12-05, with the reason
   "Seem slike we will need it yes?" (as written), and asked: "Add the replacement with shortcut tags now". conductor#215 replaces
   it: OTP's logger file handler for the app log, and the system journal for boot output. This Card is a CI check, and
   the swap changes the Deploy (`ROADMAP-DESIGN-REVIEW.md`, "A shell script that rotates the log").

## Alternatives

- **A CI step in shell.** A new shell script for a check against shell scripts; and `mix precommit` would not run it.
- **A Credo check.** Credo reads Elixir source files only, and a script is no Elixir file.
- **The list as comments in each script.** A new script could then list itself; one file is the one place to review.

## Consequences

- A pull request that adds a shell script fails until it rewrites the step in Elixir or the Owner lists the script.
- The test stand-ins in `test/fixtures/shell/` are on the list. A new stand-in can be an Elixir script instead.
