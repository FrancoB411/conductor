# 0033: The CommandPicker Picks StartEngineer for Each Event of a Card in Build, and Only Gitea Actions Statuses Make CI

**Date:** Thu 2026-12-03

**Status:** accepted. The TechLead wrote conductor#103 from a Stop of app-template#28. This record replaces the
fourth consequence of [Tell the Engineer once](20261202000610-tell-engineer-on-red-ci.md): the combined CI state no
longer counts every status.

## Context

At 2:08 AM EST the Owner moved app-template#28 into Build. Conductor started no Engineer. Its pull request
app-template#29 was open already, from the old harness. Two faults stopped the Card:

1. Only `PullRequestOpen` had the fix `:start_engineer`. An open pull request passes it, so the walk stopped at
   `CIGreen`. Its fix TellEngineer failed with no Engineer, and ObanUniqueJob retried it with no end.
2. The Gitea module read the combined state of the commit. The `hold` status of the old harness failed, so CI read
   red, though each of the four Gitea Actions checks passed.

## Decision

1. **The CommandPicker picks `:start_engineer` for each Event of a Card in Build**, whatever CheckStep stops its walk.
   The fingerprint stays `<card>:start_engineer`, so ObanUniqueJob starts the Engineer once, and StartEngineer starts
   nothing when one runs (ADR 0005). The first prompt sends the Engineer to the open pull request.
2. **`PullRequestOpen` has no fix.** With no pull request, the Card waits for its Engineer, which the start of item 1
   gives. No CheckStep names the start, so the Lifecycle gives no fingerprint for it.
3. **The CommandPicker picks the merge for a Card in Review only.** Only `PullRequestMerged` of ReviewToDone names the
   merge. The guard keeps the law "at most three Commands, and no two of the same kind": a Card in Build gets the
   start, the tell or the Fresh Start, and the move. Lean checks the new proofs.
4. **The Gitea module counts only the statuses of Gitea Actions jobs.** A job links its status to its run,
   `/<org>/<repo>/actions/runs/<n>/jobs/<n>`. A status with another link, or none, such as `hold`, does not change CI.
   With no job status, CI is nil, and the Conductor waits. A `failure` or an `error` job gives `failure`. Gitea counts a
   `skipped` or a `warning` job as passed, so the Gitea module counts them as passed too.
5. **The Engineer Adapter fills the first prompt and passes its text to the module of the tool**, in `start/2` and
   `fresh_start/2`. The prompt belongs to no tool ([0008](0008-prompts-in-one-folder.md)). So the test Engineer gets the
   real first prompt, and the Card test reads the prompt that the started Engineer got.

## Alternatives

- **TellEngineer starts the Engineer when none runs.** Rejected: a Card whose CI runs, or whose walk stops at another
  CheckStep with no fix, still gets no Engineer.
- **A second list of Commands next to `pick/2`, as `report/1` is.** Rejected: the laws would not cover the start, and
  the EventBus would hand two starts of one Event to ObanUniqueJob.
- **The checks that master requires, from the branch protection.** Rejected for now: the read token cannot read the
  branch protection. The CheckStep `RequiredChecksReported` of the guide needs that read later.

## Consequences

- A Card in Build gets an Engineer once, also when its pull request is open before the Owner's move.
- An Engineer whose session stopped still gets no second start while its job stays in Oban (ADR 0005).
- A status that a person or a script writes never turns CI red or green. Only a CI job does.
- A CI job outside Gitea Actions does not count. Such a job needs a change of the Gitea module.
