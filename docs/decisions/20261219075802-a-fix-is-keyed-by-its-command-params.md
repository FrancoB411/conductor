# A Fix Is Keyed by Its Command's Params

## Context

Card conductor#557 sat green and behind master for about 8 hours. On Fri 2026-12-18 at 21:52:55Z, Gitea reported
`mergeable:false` for a moment after a push. NoConflicts' fix ran `update_branch`, keyed by head `34af8445`, and the
update changed nothing. Each fix Command had a hand-written key in `Lifecycle.fingerprint/3`, and the key of
`update_branch` was the head only. ObanUniqueJob keeps each key for ever, so it dropped each later update of that head:
MasterCurrent's fix, a later real conflict and the merge queue's update. The input of an update is the head and the
master commit it lacks, and the GitHost Fact named that commit all along (`behind`).

Record [0021](0021-fingerprinter.md), point 4, gave a fix the fingerprint of its Check, with hand-written keys for some
fixes. Each other hand-written key was right by care, not by construction.

## Decision

The Owner decided on Sat 2026-12-19, and the TechLead wrote card conductor#574: each fix Command's fingerprint is the
Fingerprinter's hash of the Command's name and its input params. The params hold every input that the Command gets.
This replaces point 4 of [0021](0021-fingerprinter.md).

- **Each fix Command names its input params in one place.** The TechLead decided this in a comment on the Card, from
  the guide's definition "A fix's fingerprint names the input of one fix Command": a Command declares its input with
  `use Conductor.Command, input: [...]`. Each other param is context, such as the Card text and the Epic that card
  conductor#526 adds to the params of each Command. Context never enters the key, so an edit of the Card runs no fix
  again, such as a second Fresh Start.
- **The CommandPicker gives each fix every input, with `fix: true`.** `update_branch` names `master`, `find_shortcuts`
  names `listed`, the notice of a stale Epic test names `scenarios`, `tell_engineer` names `commit`, and the Fresh
  Start of a failed review names `review`. Each commit comes from the Event's `head`.
- **ObanUniqueJob keys it.** `ObanUniqueJob.enqueue/2` gives a fix Command the key `Fingerprinter.key/2`: the hash of
  its name and input params, with `:again-<at>` for a request to run its Check again. The Card asked the CommandPicker
  to hash, but Lynx models no SHA-256, so a hash in `pick/1` would leave its laws unproven. The Card named this
  fallback.
- **The walk decides whether a fix runs, not its key.** `Lifecycle.fingerprint/3` keeps only the clauses that give
  nil. Each other stop gives the Check's fingerprint, which only says that the fix runs.

Rejected: the hash of each whole Fact that the Check reads (`facts/0`). It re-keys on `behind`, so a Card stopped at
ReviewNotFailed would get a new Fresh Start each time master moves, which restarts the Engineer.

## Consequences

- An update that changed nothing no longer drops the update for a newer master. The Engineer gets one conflict line
  for each head and master commit, not one for each head, as card conductor#49 had it.
- `merge_pull_request` is keyed by its head only. Before, any change of its pull request re-keyed it. A merge that
  fails 3 times on one head now waits for a new head, and its Stop shows it.
- The Lean lemmas of the CommandPicker changed with the shape of `CardChanged` and of the fix Commands. The laws stay as
  they were, and Lean proves them.
- At the deploy, each kept fix job has a key of the old form, so it drops no repeat of the new form. A Card that a fix
  stops at that moment gets that fix once more: a tell of red CI, a Fresh Start of a failed review, or the review of a
  commit whose review has not answered yet. A kept `tell_engineer` job of the old form names no commit, so it tells
  nothing.
