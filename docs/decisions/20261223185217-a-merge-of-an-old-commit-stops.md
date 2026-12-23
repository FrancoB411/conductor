# A Merge of an Old Commit Stops

**Date:** Wed 2026-12-23

**Status:** accepted. The TechLead picked the design in
[card 728: Conductor drops a merge of a commit that is no longer the newest of its branch, instead of trying it again, raising a Conductor error and restarting CI](https://git.dendral.net/dendral/conductor/issues/728).
It adds one case to [Commands try to pass their Checks](20261205235729-commands-try-to-pass-their-checks.md).

## Context

A merge names the commit that CI checked. On 2026-12-23 a branch update moved the branch of
[card 715: The Progress page names the repo where a finished milestone is still open, instead of showing the milestone as active with no reason](https://git.dendral.net/dendral/conductor/issues/715) three seconds before its merge ran. Gitea refused the
merge of the old commit twice, and the TechLead got two false `conductor-error` Stops. At the third try master had
moved too. So the Command updated the branch, and that ended the CI run of the new commit, after about 32 minutes of job time.

## Decision

1. **The GitHost Adapter compares the commits.** The merge already reads the pull request first. When its newest commit
   is not the one that the merge names, the Adapter sends no merge and gives `:head_moved` with both commits.
2. **It compares again after a refusal.** A push can come between the read and the merge. A moved branch wins over a
   branch behind master, so Conductor does not update it.
3. **The Command MergePullRequest cancels its job.** The walk picks a new merge when the new commit passes its Checks.

## Alternatives

- **Cancel the waiting jobs of a Card at each new commit.** Rejected: a second place must then know which jobs name a
  commit.
- **Snooze and try again.** Rejected: an old commit never becomes the newest again.

## Consequences

- An old merge gives no false Conductor error and ends no CI run.
- The Action log of the Card shows "stopped" and both commits.
- The merge makes no new call to Gitea.
- Gitea's own head check still guards a push that comes between the read and the merge.
