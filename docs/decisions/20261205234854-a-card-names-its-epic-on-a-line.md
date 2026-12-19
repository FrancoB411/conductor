# A Card Names Its Epic on an `Epic:` Line, and Conductor Reads the Epic Test on the Newest Commit

**Status:** accepted. The Engineer of
[card 201: The Owner states a goal as an Epic Feature, and Conductor closes the Epic when the Epic test of its Scenarios passes](https://git.dendral.net/dendral/conductor/issues/201)
chose items 1 to 4 when it built the design of
[Card Lifecycle, "Epic done"](../../guides/architecture/card-lifecycle.md#epic-done), which did not say how a Card
names its Epic or where the Epic test lives.

## Context

The design says that an Epic states its goal as a Feature, that a Card of the Epic keeps the Epic test current, and
that Conductor closes the Epic when the merge of a Card makes every Scenario pass. Conductor needs four answers that
the design leaves open: which Cards belong to an Epic, where the Epic test is, which commit is "the merge commit", and
how the Engineer gets the Feature.

## Decision

1. **A Card names its Epic on one line of its text: `Epic: <repo>#<number>`.** The GitHost Sensor already reads the
   Card text at each pass, so the line costs no extra call, and the TechLead writes it with the rest of the Card.
2. **The Epic test is two files named after the Epic, in the repo of the Card:**
   `test/features/epic-<repo>-<number>.feature` and its Cabbage runner `test/features/epic_<repo>_<number>_test.exs`.
   A Scenario that does not pass yet carries `@tag :gap` in the runner, and `mix test` leaves `:gap` out. So CI stays
   green while the Epic is open, and the Epic test passes in full when no `:gap` tag is left.
3. **The merged commit is the newest commit of the pull request.** The GitHost Sensor reads the Epic test on that
   commit before it sends the pull request, so the step into Done finds it. `MasterCurrent` passes before Conductor
   merges, so that commit holds master.
4. **The Command that starts the Engineer reads the Feature.** StartEngineer, FreshStart and RestartEngineer read the
   Card's Epic through the GitHost Adapter and hand its Feature to the Engineer Adapter, which adds
   `priv/prompts/engineer/epic.md` to the first prompt. An Adapter calls no Core module, so the Adapter cannot read the
   `Epic:` line itself.

Rejected: an Epic that waits on its Cards in the Git host's dependencies. The Sensor would read the dependents of each
Card at each pass, and a Card leaves the list of open blockers when it closes, which is at its merge. Rejected: the
merge commit of the Git host. The Gitea Adapter does not read it today, and when the branch holds master its files
are those of the newest commit.

## Consequences

- A Card of an Epic costs the GitHost Sensor one read of the Epic and, once its pull request has a commit, two file
  reads at each pass. A Card of no Epic costs nothing.
- The Owner merges by hand a Card whose branch is behind master: then the Epic test on the newest commit can differ
  from the one on the merge commit. The next merge of a Card of the Epic reads it again.
- The StateKeeper does not save the `:epic` Fact, as it does not save the `:shortcuts` Fact: the Sensor reads it again
  after a restart.
