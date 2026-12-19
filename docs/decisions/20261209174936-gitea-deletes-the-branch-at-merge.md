# Gitea Deletes a Pull Request's Branch at Each Merge, by a Repo Setting

**Status:** accepted. The Owner chose the Gitea repo setting on Wed 2026-12-09, in
[card 390: Conductor deletes a Card's branch when it merges the pull request, and the 154 branches already merged are gone from Gitea and GitHub](https://git.dendral.net/dendral/conductor/issues/390).

## Context

The push mirror copies each branch of dendral/conductor to GitHub, so the public repo showed 157 branches, most of
them the branches of merged Cards. Conductor's merge (`merge/2` of the Gitea module) does not ask Gitea to delete the
branch. The cassettes of the tests match each recorded request on its body, so a new field in the merge request needs
three new recordings of a real merge, which only the reviewer's token can make.

## Decision

1. **The Owner ticked the Gitea repo setting "Delete pull request branch after merge by default" on dendral/conductor.**
   Gitea deletes the head branch at each merge, Conductor's or the Owner's, and the push mirror removes it from GitHub
   at its next sync.
2. **Conductor's merge request stays unchanged**, so the recorded merges still replay. Rejected: the field
   `delete_branch_after_merge: true` in the merge request, which needs the three new recordings, and which a repo
   setting makes needless.
3. **A one-time cleanup deletes the branches that master already contains** (`mix conductor.prune_branches`). It
   deletes nothing with no `--delete`, and it never deletes master, a branch of an open pull request, or a branch
   that master lacks.

## Consequences

- A repo without the setting keeps its branches after a merge. The Owner decides the setting for each other repo,
  such as Dendral-Platform.
- The setting lives in Gitea, not in this repo, so no test sees it. The TechLead checks it once on a live merge.
