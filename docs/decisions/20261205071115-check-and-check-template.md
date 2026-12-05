# One Word for One Test: Check, and the Check Template

**Status:** accepted. The Owner chose the words on conductor#54: "Check, ... and then a check template", and "a
transition check is not a thing. It's just a transition with checks, correct?" (the TechLead confirmed: yes). The
Engineer of conductor#54 made the other choices below; the Owner checks them at the pull request review.

## Context

One test of Facts had three names: CheckStep, Runner and Observer. The list of a Transition had a fourth, Check
([0003](0003-walking-skeleton-loop.md) records the old words). Each extra word costs a reader time and lets a session
write the wrong module name. Conductor also read the CI status of a pull request but posted none of its own, so the
Owner could not see on the pull request why a Card waits.

## Decision

1. **Check is one test; a Transition has a list of Checks.** `Conductor.Core.Lifecycle.CheckTemplate` is the
   behaviour of each Check (`check/1`, `facts/0`, `fix/0`, `outside_work?/0`). The Checks are
   `Conductor.Core.Lifecycle.Checks.*`, and each Transition gives `checks/0`. The old sense of Check, the list of a
   Transition, is gone.
2. **The Check template replaces Runner and Observer.** `outside_work?/0` says whether a Check waits on outside work:
   the code review (`CodeReviewPassed`), the merge (`PullRequestMerged`), and the Owner's merge of an Irreversible
   Card (`Reversible`). The walk runs the Checks that only read Facts first, and keeps the order inside each group. With
   these three marked, the order of each Transition stays as it was, so the Owner still merges only reviewed code.
3. **The retired words are one list.** `priv/retired_words.txt` lists each old word and its new word.
   `Conductor.RetiredWords` fails the build on each old word in lib, guides, docs, priv, test, config and ROADMAP.md.
   CI runs it with plain `elixir scripts/check-retired-words.exs` on every pull request, as the shortcut check of
   conductor#119 does, because CI skips `mix test` on a pull request that changes only guides or docs. It is Elixir,
   not a shell script ([the rule](20261205053910-shell-scripts-on-an-allowed-list.md)); the Owner chose this over the
   two shell scripts of the Card on 2026-12-05.
   It skips `docs/decisions/` (a record keeps its words), `test/cassettes/` (recorded real Gitea answers) and the
   feature file of conductor#54, whose Story names an old word. The Engineer adapter's `ClaudeCode.Runner` became
   `ClaudeCode.Programs`, so `Runner` keeps one meaning: none.
4. **Each Check and Command is a term.** `test/architecture/term_parity_test.exs` fails when a Check or a Command has
   no bold term in `guides/ubiquitous-language.md`; the guide got a Commands section for it.
5. **Conductor posts each Check as a commit status.** After each walk of a Card with a pull request, the StateKeeper
   publishes a `ChecksRan` Event when the commit or the results of the Checks the walk ran changed. The CommandPicker
   picks PostChecks with the fingerprint `<card>:checks:<commit>:<hash of the results>`, and the Gitea Adapter posts
   `conductor/<Check>`: `success` with `pass`, `failure` with `fail`, `error` with `out of budget`, or `<score>/<max>,
   pass` for a Score. The Checks of `DraftToBuild` have no commit and are not posted. The CI result that CIGreen
   reads leaves out each `conductor/` status, or a posted failure would keep CI red for ever.

## Alternatives

- **Gate** for the list of a Transition, as in Stage-Gate: "Gate" can mean anything.
- **Criterion** for one test: clumsy.
- **A shell script for the word check**, as the Card first planned: the Owner's rule since conductor#227 is Elixir.
- **Igniter for the rename:** the Owner asked for a rename by hand; the compiler and the word check catch every missed
  name.

## Consequences

- The fingerprint of a Check holds its module name, so each saved fingerprint changes once at the Deploy. The only fix
  Command keyed by a Check's fingerprint is the merge; a Card that waits on its merge gets the merge picked once more,
  and the GitHost merges only the commit that CI checked.
- The Owner can make the `conductor/` statuses required in the branch protection of a repo; that is a later Card.
- The text of conductor#33 and conductor#49 names the old words; the TechLead updates it.
