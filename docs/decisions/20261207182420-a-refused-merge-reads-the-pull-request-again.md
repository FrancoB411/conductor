# A Refused Merge Reads the Pull Request Again, So a Branch That Master Passed Is Updated at Once

**Status:** accepted. The Owner approved the design of
[card 308: A merge refused because master moved updates the branch at once, so two merges in the same second never leave a Card waiting for hours](https://git.dendral.net/dendral/conductor/issues/308)
on Mon 2026-12-07.

## Context

On Mon 2026-12-07 at 10:06:56 AM EST, a manual `Oban.retry_job` ran 4 merges in the same second. Card 127 merged.
Gitea refused the merges of cards 132, 302 and 121 with a 409 "PushRejected": "The head branch is behind the base
branch" and "cannot lock ref 'refs/heads/master'". Each job waited for an Oban retry about 19 hours later.

The update path of [card 49](20261205235729-commands-try-to-pass-their-checks.md), item 4, updates a branch behind
master and goes on. But `Gitea.merge/2` decided "behind master" from its read of the pull request before the merge.
Master moved between that read and the merge, so the read said "not behind", and the refusal was an error that Oban
tried again with its backoff.

## Decision

After Gitea refuses a merge, `Gitea.merge/2` reads the pull request again and decides "behind master" from that read.
A branch that lacks the newest master then gets the update of card 49, its CI and its merge. Any other refusal stays
an error. It costs one more read, only on a refusal. When the second read fails, the refusal stays an error, and
Oban tries the merge again.

The alternatives:

- **A Gitea merge queue.** Gitea 28.3.0 has none: its swagger has only `POST /repos/{owner}/{repo}/pulls/{index}/merge`.
- **Gitea auto-merge** (`merge_when_checks_succeed`). It does not update a branch. The branch rule "Block merge if the
  pull request is outdated" is on for master, so the auto-merge waits for the next push. Conductor merges only when CI
  is green already, so Gitea merges at once: the same race. It also moves the merge out of the Authorizer and the
  column check.
- **An Oban queue with limit 1 for merges.** It orders only Conductor's own merges, not a merge by the Owner. It needs a
  queue option for each Command, and the update path stays needed.

## Consequences

- Two merges in the same second cost the second Card one update and one CI run, not hours.
- The Gitea twin of the tests moves master between the read and the merge on demand (`Twin.race_merge/1`). No cassette
  holds that race: the twin answers with the words that card 308 quotes.
