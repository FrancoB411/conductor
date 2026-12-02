# 0003: The Loop Starts as a Walking Skeleton, and the Merge Is the Fix of a CheckStep

**Date:** Sat 2026-11-28

## Context

Conductor had its gates (boundaries, Credo checks, Scopes) and no loop (`dendral/conductor#15`).
Each part of the loop must be built and tested inside the whole path, not alone.
The Stage of a Card is the Stage before the first Transition whose Check does not pass (`guides/architecture/card-lifecycle.md`, section 2).
With CI green as the last CheckStep of ReviewToDone, a Card would show Done before Conductor merged its pull request.
The guides named one part two ways: "Jobs" (`runtime/jobs/`) and ObanUniqueJob.

## Decision

1. **A walking skeleton.** One scenario test moves one Card from Draft to Done through the real StateKeeper, EventBus, CommandPicker, ObanUniqueJob and one Command, with an in-memory GitHost Adapter (`test/support/fake_git_host.ex`) in place of Gitea. Each later card makes one part real.
2. **The merge is a fix Command.** ReviewToDone ends with the CheckStep `PullRequestMerged`, whose fix Command is `:merge_pull_request`. When CI is green and the pull request is not merged, the walk stops at `PullRequestMerged`, the Card stays in Review, and the CommandPicker picks the merge. The Card is Done once the GitHost Sensor reads the merged pull request.
3. **The EventBus hands each Event to the CommandPicker.** `EventBus.publish/1` broadcasts the Event to the Displays through `Phoenix.PubSub`, and sends each Command that the CommandPicker picks to ObanUniqueJob (`guides/architecture/loop-and-state.md`, step 4).
4. **One name.** The part that runs each Command once is ObanUniqueJob (`runtime/oban_unique_job.ex`). The word "Jobs" leaves the guides (Owner, Sat 2026-11-28).
5. **The shared loop is the Poller.** The guides name the shared loop of every poll loop `Conductor.Runtime.Poller` (`runtime/poller.ex`). The Timers cards build it (Owner, Sat 2026-11-28).

## Alternatives

- **The CommandPicker picks the merge when the Card is in Review with CI green**, with no `PullRequestMerged` CheckStep. Rejected: the walk would then put the Card in Done before the merge.
- **A subscriber process between the EventBus and the CommandPicker.** Rejected for now: it adds a process and a wait in every test, and the guides name the EventBus as the part that hands each Event to the CommandPicker.
- **One Sensor for the column and the pull request.** Rejected: the guides give the Board Sensor and the GitHost Sensor one job each.

## Consequences

- Every later card runs the Draft to Done scenario, so a card that breaks one part of the loop fails CI.
- Two shortcuts stay, each tagged in the code: the fingerprint of the merge is the pull request's newest commit (the Fingerprinter card replaces it), and the StateKeeper keeps its Facts in memory (the Storage card saves them).
- Closed: the StateKeeper saves its Facts since [0011](0011-facts-in-sqlite.md). The shortcut of the fingerprint stays.
- Closed: the Fingerprinter hashes the Facts of `PullRequestMerged` since [0021](0021-fingerprinter.md), so the shortcut of the fingerprint goes.
