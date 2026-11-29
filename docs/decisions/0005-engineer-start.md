# 0005: Conductor Starts One Engineer for Each Card in Build, Guarded by the Card's `tmux` Session

**Date:** Sun 2026-11-29

## Context

`dendral/conductor#20` removes the first hand step of the lifecycle: the TechLead started each Engineer by hand, and a Card stopped when it forgot (conductor#17 waited about 3 hours on Sat 2026-11-28).
The Owner decided five points (Sat/Sun 2026-11-28/29):

1. The trigger is the Owner's drag of a Card into Build. The Conductor board has no Ready column.
2. A reconcile reads the board and makes each Card agree with it, at the start of Conductor and every 10 seconds.
3. The timer is `Conductor.Runtime.Poller` on `Periodic` (the `parent` package).
4. Webhooks come later, with the API and Authenticator card.
5. The Engineer command is a config value, so Conductor stays agent-agnostic. Each Card has one clone under a configured folder.

The StateKeeper keeps its Facts in memory. After a restart, the walk of every Card is new, and the CommandPicker picks the start again. So Conductor needs a guard that outlives a restart, and that tells whether a Card's Engineer runs.

## Decision

1. **The guard is the Card's `tmux` session.** The StartEngineer Command asks the Shell Adapter whether the session `card-<repo>-<n>` runs. When it runs, the Command makes no clone and starts no session. A `tmux` session outlives a Conductor restart, and one call answers it.
2. **ObanUniqueJob drops a repeat too.** The fingerprint of the start is `<card>:start_engineer`, so a second start of the same Card is dropped while its first job is kept in the database.
3. **The clone and the command.** The clone is `<folder>/<repo>-<n>`, from `<repo_base>/<repo>.git`. The session runs the configured Engineer command (`ENGINEER_COMMAND`) in the clone. A folder that holds a clone already stays as it is.
4. **The `Building` label comes after the session, each time the Command runs.** A failed label add retries, and the retry starts no second Engineer. Conductor never reads the label.
5. **The reconcile moves a Card forward only.** When the Stage of a Card is later than its column, the MoveCard Command moves the Card into the column of its Stage, once for each Stage (fingerprint `<card>:<stage>`).
6. **A Card goes to Review only on green CI.** `BuildToReview` holds `PullRequestOpen` and `CIGreen`, so an open pull request whose CI is pending or failed keeps the Card in Build.
7. **Conductor never merges in this card.** The Owner merges by hand until card 6b adds `Reversible`. The CommandPicker picks the merge only when config sets `:auto_merge`, which no environment variable sets; only the walking-skeleton test of conductor#15 turns it on.
8. **Only production runs the reconcile** (`BOARD_POLLER_ENABLED=true`), so a preview or a dev copy of Conductor starts no Engineer.

## Alternatives

- **Read the `Building` label.** Rejected: the guide forbids a decision on the label (card-lifecycle.md, "The Building label").
- **A process registry of the running Engineers.** Rejected: it dies with Conductor, so after a restart a second Engineer would start.
- **The Oban job alone.** Rejected as the only guard: a job that was discarded, or a database that was rebuilt, would start a second Engineer while the first one runs.

## Consequences

- One Card gets one Engineer, also after a restart or a Deploy.
- An Engineer whose session stopped gets no new start while its completed job stays in Oban. The card that removes the `Building` label when an Engineer stops handles it.
- Production needs `tmux` and `git` where Conductor runs, and `BOARD_POLLER_ENABLED`, `ENGINEER_FOLDER` and `ENGINEER_COMMAND` (in `config/prod-env.names`). A `dendral/Dendral-Platform` card sets them in Terraform.
