# 0021: The Fingerprinter Hashes Every Fact That a CheckStep Reads

**Date:** Wed 2026-12-02

**Status:** accepted. It closes the last shortcut of [0003](0003-walking-skeleton-loop.md): the fingerprint of the
merge was the newest commit of the pull request. The TechLead wrote conductor#71 on the Owner's "Yes".

## Context

The guides state the rule: the Fingerprinter builds the fingerprint of a CheckStep from every Fact that the CheckStep
reads (`validation-and-review.md`, section 3; `modules.md`, section 5, item 5). The code used the newest commit as the
fingerprint of the merge. So a change that is not a new commit (a CI run again on the same commit, a new pull request
on the same commit, and later the Card text, a label or an approval) did not run the Check again. conductor#70 needs
its risk Score to change when the Card text or the diff changes.

The merge job used the fingerprint as the commit to merge.

## Decision

1. **Each CheckStep names the Facts it reads** in a `facts/0` callback, such as `[:pull_request]`.
2. **`Conductor.Core.Fingerprinter` hashes the named Facts.** It writes the CheckStep and each named Fact, by name and
   value, as one JSON array: map keys sorted, CRLF changed to LF, and the spaces at the end of each line removed. It
   gives `v1:<hex>` of the SHA-256 of the bytes.
3. **Lifecycle reuses a saved result while its fingerprint stays the same.** `Lifecycle.walk/3` takes the saved
   results, runs a CheckStep only when its fingerprint changed, and gives the new results back. The StateKeeper keeps
   them in memory, one for each CheckStep of a Card.
4. **The fingerprint of a fix Command is the fingerprint of the CheckStep that stops the Walk.** Two fix Commands keep
   their own fingerprint. StartEngineer keeps `<card>:start_engineer`, so StartEngineer starts the Engineer once for
   each Card. TellEngineer (conductor#66) keeps the newest commit, so TellEngineer tells the Engineer once for each red
   commit, and names that commit.
5. **MergePullRequest names its commit in its own argument, `head`.** The `CardChanged` Event carries the newest
   commit, and the CommandPicker puts it in the MergePullRequest Command. The merge job no longer uses the fingerprint
   as the commit to merge.
6. **One pull request, not two Cards.** `changing-code.md` asks for an Expand and a Contract Card when the new version
   reads data that the old version saved. The new hash reads no saved fingerprint: production never merges
   (`:auto_merge` is off, and no setting turns it on), so no saved merge job exists. The fingerprints of StartEngineer
   and TellEngineer do not change, so their saved jobs stay valid.
7. **A fitness test checks the lists.** `test/architecture/fingerprint_lists_test.exs` fails, and names the module,
   when a CheckStep of `lib/` names no Facts, or gives a different result when the test keeps only the Facts it names.

## Alternatives

- **One fingerprint for the whole Walk, the hash of all Facts.** Rejected: a change of any Fact would run every
  CheckStep again, and a Runner (an AI review) would run on a change it does not read.
- **The CheckStep computes its own fingerprint.** Rejected: each module would repeat the hash, and the guides give
  the job to one Fingerprinter.
- **Save the results in `card_states`.** Rejected for now: the Card keeps that out of scope (ADR 0011). Today every
  CheckStep is a pure Observer, so a restart runs each one again at no cost. The first Runner Card saves its results.

## Consequences

- When CI runs again on the same commit, or the Engineer opens a new pull request on the same commit, the
  Fingerprinter gives a new fingerprint of MergePullRequest, so ObanUniqueJob runs MergePullRequest again.
- When the Owner moves the Card on the Board, the fingerprint of MergePullRequest stays the same, because
  `PullRequestMerged` does not read the column.
- When the `facts/0` of a CheckStep misses a Fact, Lifecycle reuses a result for inputs the CheckStep did not see. The
  fitness test finds it only for the sample Facts it tries. The Engineer adds the samples of a new kind of Fact to
  `test/support/fingerprint_lists.ex`.
- A restart runs each CheckStep again, because the saved results live in memory.
