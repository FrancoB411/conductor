# Conductor Takes a Card's Pull Request From Gitea's Own Link

## Context

Point 4 of [ADR 0004](0004-gitea-adapter.md) gave Conductor its own rule for the link between a pull request and its
Card: the pull request whose body's first line is `Closes <repo>#<n>` or `Closes <org>/<repo>#<n>`. Gitea has another
rule. It links a pull request to an issue when the body names the issue with a close keyword (close, closes, closed,
fix, fixes, fixed, resolve, resolves, resolved; any case, an optional colon) and `#<n>` or `<owner>/<repo>#<n>`, on any
line. It saves its decision as a `pull_ref` item of the issue's timeline, with `ref_action` `closes`. An edit that
removes the keyword sets `ref_action` to `neutered`. A merge closes only the issues with `closes`.

Two rules for one fact drifted apart (conductor#160). On Fri 2026-12-04, Conductor did not read `Closes #<n>`: Cards
waited in Build with green pull requests, and conductor#106 stayed in Review after its merge. Gitea did not read
`Closes conductor#<n>`, the form that Conductor's Engineer prompt asked for: conductor#99 did not close on its merge,
and an edit to that form neutered the link of conductor#141, #140 and #58.

## Decision

The Owner approved the design of conductor#160 (Fri 2026-12-04). This record replaces point 4 of ADR 0004.

1. **Gitea's link is the one rule.** The Gitea Adapter reads the Card's timeline and keeps the `pull_ref` items with
   `ref_action` `closes` from the Card's own repo. The open pull request comes first, then the merged one, and of two
   the one with the highest number. It reads that pull request (`GET pulls/<n>`) for its newest commit. `neutered`,
   `none` and a closed pull request that is not merged do not count. Both callers use it: the read of the Card's pull
   request, and the merge.
2. **A pull request that Gitea does not link is a Stop.** With no link, the Adapter looks for an open pull request on
   the Card's branch (`*/<n>-*`, or `<n>-*`, which Engineers also write). The Fact names it as `unlinked`, and names no
   pull request. A Card in Build with an idle Engineer and an unlinked pull request gets the Stop
   `pull-request-unlinked`, whose text names the pull request and the form `Closes #<n>`.
3. **The prompts name the form.** The Engineer's first prompt and its prompt on red CI name `Closes #<n>`.
4. **A one-time repair.** `mix conductor.repair_links` closes each open Card of the Board's repos that has a merged
   pull request on its branch and no link, with a comment that names the pull request, and moves it to Done. It lists
   each open pull request with no link. It changes no pull request.

## Alternatives

- **Copy Gitea's rule into Conductor.** Rejected: two copies of one rule drift again, and a copy misses Gitea's
  neutering and its check of the writer's rights.
- **Fix the prompts only.** Rejected: it does not fix the Cards that already wait, and a wrong form stays silent.

## Consequences

- A Card's pull request is always the one that Gitea closes the Card with on the merge.
- One timeline read and one read of the pull request for each Card at each read, in place of a scan of every closed
  pull request. A Card with no link adds one scan of the open pull requests, to find an unlinked one.
- Gitea answers `null` for an empty page of a timeline; the Adapter reads it as a page with no items.
- A pull request in another repo that closes the Card: Gitea closes the Card on its merge, but Conductor does not see
  the pull request, because the Fact names no repo. Accepted for now.
- After the deploy, the PullRequest Fact holds one more field, so each CheckStep that reads it runs once again, and a
  fix Command with a new fingerprint can run once more.
