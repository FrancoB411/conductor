# The Laws of Conductor's Core

This catalog writes down each law of `Conductor.Core` (`lib/conductor/core/`), where it lives in the code, and the one
check that proves it at the lowest cost. Card 135 builds the checks from it, split into Cards by module group. The
Owner reviews the catalog first ([card 137](https://git.dendral.net/dendral/conductor/issues/137)). It reads the code
of `origin/master` at commit `9dbe916` (2026-12-05).

A law is a rule that holds for any input, not only for the inputs a test picks. A Check of the lifecycle is one module;
a check of a law is a test or a proof. This catalog writes "Check" for the lifecycle module and "check" for the proof.

## How the catalog picks the check of each law

Each law gets one check, and one line that says why. The kinds, from cheapest to costliest:

1. **A unit test over the whole input.** When the input is finite and small (such as the four Stages and the four
   columns), one test that lists every input is a complete proof. It costs one ExUnit test and no library.
2. **A property test** (StreamData, a test dependency already; `test/conductor/core/code_review_test.exs:219` holds the
   first one). It tries many generated inputs and shrinks a failure to the smallest input. It fits any pure function,
   also one that uses `Enum`, `Regex`, `String`, `Map` iteration, `:crypto` or `DateTime`, which Lynx does not
   translate. It does not prove the law for every input.
3. **A Lean proof through Lynx** ([ADR 0023](../decisions/0023-commandpicker-laws-with-lynx.md); `config/laws.exs`;
   `test/laws/support/command_picker_laws.ex`). It proves the law for every input, but only for code in the Elixir
   subset that Lynx translates: pattern matches, guards, function clauses, `<>`, no `Enum`, no dot access, no
   interpolation, no I/O. A proof changes when the code, Elixir or Lynx changes, and the `laws` job of CI is the slowest.

The rule: a Lynx proof where the code is in that subset today, with no rewrite, and the law guards a Command that acts
outside Conductor (a merge, a move, a start, a Fresh Start). A unit test where the input is finite. A property test
otherwise. Only `Conductor.Core.CommandPicker.pick/1` and the functions it calls are in the subset today, so only
CommandPicker laws take a Lynx proof. The 30-day trial of [card 64](https://git.dendral.net/dendral/conductor/issues/64)
decides whether Lynx stays (about 2027-01-02). Until the Owner decides, card 135 writes each law marked "Lynx" as a
property test with the same text; if Lynx stays, the Engineer moves it to `command_picker_laws.ex`. The text of a law
for a Lynx proof is a proposal only: the Owner approves it first ([ADR 0023](../decisions/0023-commandpicker-laws-with-lynx.md)).

**Generators for card 135.** One module, `test/support/core_generators.ex`, gives real-shaped Facts: a Card name
`<repo>#<n>`; a `Card` Fact with and without the label `change/irreversible`; a column of the four, nil (off the
Board) or absent; a `PullRequest` Fact with `number` nil or set, a `head` of 7 hex signs or nil, a `ci` of
`success`, `failure`, `error`, `pending` or nil, `merged` true or false, and a list of files; a `CodeReview` Fact of
the head or of an older commit with a verdict of `pass`, `fail` or `stop`; and the walk result of those Facts. Each
property names its ZOMBIES states in its name, as the unit tests do. The StateKeeper builds these Facts with
`Conductor.Core.Facts.put/2`, so a generator that calls `put/2` on generated Facts gives the shapes the StateKeeper
holds.

**Candidate bugs.** A law entry names an input that seems to break the law now, as a candidate bug. The list at the end
repeats each one with its input. Card 135 records each one on its Card, fixes it in the pull request when the fix is
small and revertible, and names the others for the Owner.

---

## 1. The lifecycle

### 1.1 `Conductor.Core.Lifecycle` (`lib/conductor/core/lifecycle.ex`)

`walk/3` gives the Stage of a Card from its Facts, the fix Command of the Check that stops it and that fix's
fingerprint. `ran/2` lists the Checks the walk ran after `DraftToBuild`.

The walk uses two kinds of fingerprint:
- **A Check's fingerprint** names the Facts that the Check reads. The StateKeeper saves it with each result, for a
  pass and for a fail. On the next walk, the StateKeeper compares it with the new one: when they are the same, the
  StateKeeper reuses the saved result; when they differ, it runs the Check again.
- **A fix's fingerprint** names what the fix Command acts on, such as the newest commit. ObanUniqueJob runs the fix
  once for each fix fingerprint. When the walk names no fix, it gives no fix fingerprint.

In the laws below, "the fingerprint" of a walk result is the fix fingerprint.

**Law 1.1.1. The same Facts and saved results always give the same walk.** `walk(card, facts, saved)` called twice
gives the same result, for any Facts and any saved results.
- Where: `lifecycle.ex:52-76`.
- Check: property test, `test/conductor/core/lifecycle_laws_test.exs` (conductor#411). Why: the walk uses
  `Enum.reduce_while`, which Lynx does not translate; the unit test `lifecycle_test.exs:171` checks one input.

**Law 1.1.2. Saved results never change the Stage.** For any Facts: `{result, results} = walk(card, facts, %{})`, then
`walk(card, facts, results) == {result, results}`. And for any saved results whose fingerprints do not match the
Facts, the walk gives the same result as with none.
- Where: `lifecycle.ex:112-128` (`first_fail/3`).
- Check: property test, `test/conductor/core/lifecycle_laws_test.exs` (conductor#411): the walk with the saved results
  of earlier walks, as the StateKeeper holds them, equals the walk with none. Why: the reuse of a saved result is the
  one place where a stale result could change a Stage; the earlier walks of a generated history leave saved results
  whose fingerprints match or do not match the newest Facts, which no unit test lists.

**Law 1.1.3. The Stage is the `from` of the first Transition with a Check that does not pass, and `done` when all
pass.** For any Facts, the result's `stage` is `:draft`, `:build`, `:review` or `:done`, and the Transitions before
the stopping one all pass.
- Where: `lifecycle.ex:55-75`.
- Check: property test. Why: the test re-runs each Check's `check/1` on the same Facts in the walk's order and compares;
  the walk uses `Enum`.

**Law 1.1.4. A Card in the Draft column stays in Draft, whatever its other Facts.** For any Facts whose `:column` is
not `Build`, `Review` or `Done` (also nil or absent), the walk gives `%{stage: :draft, fix: nil, fingerprint: nil}`. This
holds also for a merged pull request.
- Where: `lifecycle.ex:55-57`, `moved_into_build.ex:11-12`.
- Check: property test. Why: it guards the Owner's first approval for any pull request shape; a merged pull request in
  Draft is the input a person forgets.

**Law 1.1.5. A merged pull request of a Card past Draft ends the walk: `done` with no fix and no fingerprint.** For any
Facts with `pull_request.merged == true` and a column of `Build`, `Review` or `Done`, the walk gives
`%{stage: :done, fix: nil, fingerprint: nil}`, and `results` holds no new result for a Check of `BuildToReview` or
`ReviewToDone`.
- Where: `lifecycle.ex:53-57`.
- Check: property test. Why: the unit test `lifecycle_test.exs:141` lists the columns and CI results; a property adds
  any code review and any failed commits, and checks that no later Check ran.

**Law 1.1.6. When the walk names no fix, it gives no fix fingerprint.** For any Facts, `result.fix == nil` implies `result.fingerprint == nil`.
- Where: `lifecycle.ex:134`.
- Check: property test. Why: one line of code, but the CommandPicker relies on it for every Event; a property over any
  Facts costs one `check all`.

**Law 1.1.7. A fix of `:tell_engineer` comes only in Build.** For any Facts, `result.fix == :tell_engineer` implies
`result.stage == :build`. `CIGreen` is in both `BuildToReview` and `ReviewToDone`; within one walk it gives the same
result twice, so it never stops a Card in Review.
- Where: `lifecycle.ex:59-75`, `review_to_done.ex:18`.
- Check: property test. Why: the CommandPicker's `tell_engineer` clause (`command_picker.ex:233-243`) does not check
  the Stage, so this law is what keeps the red-CI prompt out of Review; two modules together, which Lynx cannot see.

**Law 1.1.8. `ran/2` lists exactly the Checks the walk ran after `DraftToBuild`, each once, each with a result.** For any
Facts: `{_, results} = walk(card, facts, saved)`, then `ran(facts, results)` holds no `nil` result, no Check of
`DraftToBuild`, no Check twice, and it is empty when the Stage is `:draft` or the pull request is merged.
- Where: `lifecycle.ex:86-108`.
- Check: property test. Why: `ran/2` reads the saved results back by a second walk of the Transition lists; the two
  walks drift apart only on inputs nobody listed (the unit tests at `lifecycle_checks_test.exs:49-77` list four). A
  `nil` result would post the text `nil` as a commit status (`checks_ran.ex:53`).

**Law 1.1.9. The fingerprint of a fix names what the Command acts on.** For `:tell_engineer` and `:review_code` the
fingerprint is the pull request's `head`; for `:fresh_start` it is the reviewed commit; for `:review_code` it is nil
when a review of the head exists already; for `:merge_pull_request` it is the fingerprint of `PullRequestMerged`'s
Facts.
- Where: `lifecycle.ex:134-155`.
- Check: property test. Why: five clauses over any Facts; a unit test per clause exists in part
  (`lifecycle_test.exs:95-139`), and one property states the whole table.

**Law 1.1.10. The walk names the merge only when the gate holds.** For any Facts and any earlier walks, a fix of
`:merge_pull_request` implies: the Stage is `review`; the column is Build, Review or Done (the Owner's move into
Build approved the Card); the `Card` Fact has no `change/irreversible` label; the pull request is open and not merged;
CI is `success` with `ci_commit` the head; the `:required_checks` Fact is of the head and each required check
reported; a code review of the head passed; and no blocker is open. A Check that cannot read its Fact fails the gate
(Law 1.4.7).
- Where: `lifecycle.ex`, `walk/3`, and the Checks of `BuildToReview` and `ReviewToDone`.
- Check: property test, `test/conductor/core/merge_gate_test.exs` (conductor#408). Why: the walk uses `Enum`, and a
  Lean proof would need about 850 lines rewritten. The spec is a list written by hand over raw Facts, not
  `ReviewToDone.checks/0`, so a deleted Check fails it. The generator folds earlier walks into the saved results, as
  the StateKeeper does (Law 1.1.2).

**Law 1.1.11. The order of one Fact of each kind does not matter.** For one Fact of each kind that the Checks read
(blockers, `Card`, column, pull request, required checks, code review, a request to run a Check again), the
StateKeeper's fold of them with `Facts.put/2`, with a walk after each put, gives the same walk in any order. Two Facts
of one kind are last-write-wins by design, so the law is about Facts of different kinds.
- Where: `facts.ex`, `put/2`; `approval.ex`, `approve/1`; `lifecycle.ex`, `walk/3`.
- Check: property test, `test/conductor/core/lifecycle_laws_test.exs` (conductor#411). Why: the Sensors send their
  Facts in no fixed order, and `put/2` also updates the failed commits and the approval; a property tries the orders
  that no unit test lists.

**Law 1.1.12. A better Fact on the same head never lowers the Stage.** For any Facts and any earlier walks, the walk
after one of these Facts gives the same Stage or a later one: CI of nil or `pending` becomes `success` on the head; a
passed code review of the head comes; the open blockers close; the `change/irreversible` label goes; the column moves
from Draft into Build.
These Facts lower the Stage on purpose, so the law leaves them out:
- a new head, which resets CI and the code review ([card-lifecycle.md](../../guides/architecture/card-lifecycle.md));
- a move back to Draft, which withdraws the Owner's approval;
- a new blocker, red CI, a failed code review, a conflict, a `WIP:` title or a new label, which stop the Card.
- Where: `lifecycle.ex`, `walk/3`, and each Check.
- Check: property test, `test/conductor/core/lifecycle_laws_test.exs` (conductor#411). Why: a Check that fails on a
  better Fact would send a Card back with no cause; a property over any Facts tries each better Fact on every Stage.

### 1.2 `Conductor.Core.Lifecycle.CheckTemplate` (`lib/conductor/core/lifecycle/check_template.ex`)

**Law 1.2.1. `order/1` is a stable partition.** For any list of Check modules, `order(checks)` holds the same modules,
every Check with `outside_work?() == false` comes before every Check with `true`, and the order inside each group is
the order of `checks`.
- Where: `check_template.ex:27-30`.
- Check: unit test over the whole input. Why: the input is the three Transition lists (`lifecycle_checks_test.exs:44`
  checks them); a property over fake modules buys nothing more.

**Law 1.2.2. A Check reads only the Facts it names.** For each Check module and any Facts,
`check(facts) == check(Map.take(facts, facts()))`.
- Where: `check_template.ex:16-18`; each Check's `facts/0` and `check/1`.
- Check: property test. Why: the fitness test `test/architecture/fingerprint_lists_test.exs` checks it on a fixed
  list of Facts; the property form costs one `check all` over the eight Checks and generated Facts, and is the law that
  makes saved results safe (Law 1.1.2).

**Law 1.2.3. A Fact of nil and an absent Fact give the same result.** For each Check and any Facts,
`check(Map.put(facts, name, nil)) == check(Map.delete(facts, name))` for each `name` in `facts()`. The Fingerprinter
gives both the same fingerprint (`fingerprinter.ex:19`, `Map.get`), so the walk reuses one result for both.
- Where: `fingerprinter.ex:19`; each Check's `check/1`.
- Check: property test. Why: the Fingerprinter and the eight Checks must agree, or a saved result lies; this is the
  case the fingerprint cannot tell apart.

### 1.3 The Transitions (`lib/conductor/core/lifecycle/transitions/`, `lifecycle/transition.ex`)

`Conductor.Core.Lifecycle.Transition` is the behaviour (`from/0`, `checks/0`); it has no function and no law of its
own.

**Law 1.3.1. The three Transitions go Draft, Build, Review, in that order, and each Check list holds each Check once.**
`DraftToBuild.from() == :draft`, `BuildToReview.from() == :build`, `ReviewToDone.from() == :review`; each `checks/0`
has no repeat; each Check module implements `CheckTemplate`.
- Where: `draft_to_build.ex:9,13`, `build_to_review_modules.ex:12,19`, `review_to_done.ex:12,18`, `lifecycle.ex:38`.
- Check: unit test over the whole input. Why: three fixed lists.

**Law 1.3.2. The merge comes last, after `Reversible`; the code review comes after CI and before the branch update.**
In `ReviewToDone.checks/0`, `Reversible` comes before `PullRequestMerged`, and `Shipped` is last. In
`BuildToReview.checks/0`, `RequiredChecksReported` comes before `CIEnded`, `CIEnded` before `CIGreen`, then
`NoShortcuts`, `CodeReviewPassed`, `CommentAnswered` (conductor#696), `Reversible` and `MasterCurrent` (conductor#630), so the review sees green code and a failed review
costs no branch update. `CheckTemplate.order/1` keeps these orders, since `NoShortcuts`, `CodeReviewPassed`,
`CommentAnswered`, `MasterCurrent`, `PullRequestMerged` and `Reversible` all wait on outside work.
- Where: `review_to_done.ex`, `build_to_review_modules.ex`, `check_template.ex`; `test/laws/lifecycle_laws_test.exs`.
- Check: unit test over the whole input. Why: a fixed list; the order is the design of the two approvals
  ([card-lifecycle.md](../../guides/architecture/card-lifecycle.md), "The Owner's Two Approvals").

### 1.4 The Checks (`lib/conductor/core/lifecycle/checks/`)

Each Check is a pattern match on a map. Its truth table has unit tests (`lifecycle_checks_test.exs`,
`ci_ended_test.exs`, `lifecycle_test.exs`). The laws below are the ones that hold between Checks, for any Facts.

**Law 1.4.1. A merged pull request passes every Check that reads it, but `CIEnded`, `CIGreen` and `PullRequestOpen`.**
For any Facts with `pull_request.merged == true`: `PullRequestMerged`, `Reversible`, `CodeReviewPassed`,
`ReviewNotFailed`, `NotDraft`, `CommitMatches`, `NoConflicts` and `RequiredChecksReported` give `:pass`
(conductor#122).
- Where: `pull_request_merged.ex:14`, `reversible.ex:20`, `code_review_passed.ex:22`, `review_not_failed.ex:18`.
- Check: property test. Why: four modules each hold the same first clause; a property over any Facts catches a new
  Check or an edit that drops the clause, which Law 1.1.5 then needs.

**Law 1.4.2. `CIGreen` pass implies `CIEnded` pass.** For any Facts, `CIGreen.check(facts) == :pass` implies
`CIEnded.check(facts) == :pass`. `CIEnded` passes on `success`, `failure` and `error` only; `CIGreen` on `success`
only.
- Where: `ci_ended.ex:10,17`, `ci_green.ex:14`.
- Check: unit test over the whole input. Why: the input is the `ci` string; the unit test lists the five values the Git
  host gives, and the law holds for any other string since both fail on it.

**Law 1.4.3. A failed review of the head fails `CodeReviewPassed`; a passed review of the head passes
`ReviewNotFailed`.** For any Facts not merged: `ReviewNotFailed.check(facts) == :fail` implies
`CodeReviewPassed.check(facts) == :fail`; and `CodeReviewPassed.check(facts) == :pass` implies
`ReviewNotFailed.check(facts) == :pass`. A review of an older commit changes neither.
- Where: `review_not_failed.ex:20-23`, `code_review_passed.ex:24-27`.
- Check: property test. Why: the two Checks read the same two Facts and must agree on `head` and `verdict`, or a Card
  is in two Stages at once; a property over generated reviews of the head and of older commits tries both.

**Law 1.4.4. `Reversible` fails without a `Card` Fact, and passes a reversible Card.** For any Facts not merged:
no `:card` gives `:fail`; a `:card` whose labels hold `change/irreversible` gives `:fail`; any other `:card` gives
`:pass`. `Card.irreversible?/1` and `Reversible` read the same label name.
- Where: `reversible.ex:22-25`, `card.ex:25-29`, `approval.ex:161`.
- Check: unit test over the whole input. Why: three cases; the test also asserts the label string of `Reversible`
  equals `Card.irreversible?(["change/irreversible"])`, which `card_test.exs:20` does in part.

**Law 1.4.5. `Approval.approve/1` alone decides that the Owner moved a Card out of Draft, and `MovedIntoBuild`
passes on that approval.** For any Facts: `Approval.approve(facts)` holds `:approved` only when the column is
neither nil nor `Draft`. It records it from the newest approval marker on the Card when one counts, else from the
`:card` Fact (conductor#543). `MovedIntoBuild.check(facts) == :pass` if and only if
`facts` holds `:approved`. The restore of the saved rows applies the same rule.
- Where: `approval.ex:53-59`, `moved_into_build.ex:15-16`, `state_keeper/card_table.ex:37`.
- Check: unit test over the whole input (`approval_test.exs`, `lifecycle/moved_into_build_test.exs`). Why: no module
  holds a list of the columns after Draft (conductor#560), so no two parts answer the question twice; the tests list
  the four columns and nil.

**Law 1.4.6. `NoBlockers` fails only on an open blocker.** For any Facts: `NoBlockers` gives `:fail` if and only if
the `:blockers` Fact holds at least one Card; no `:blockers` Fact gives `:pass`, so a row saved before conductor#122
does not stop its Card. The GitHost Sensor sends the Fact before the `Card` Fact, so the walk of a Card that the Owner
moved knows its blockers before `SpecValid` can pass.
- Where: `no_blockers.ex`, `inputs/sensors/git_host.ex`.
- Check: unit test over the whole input (`lifecycle_checks_test.exs`). Why: three cases.

**Law 1.4.7. `NotDraft` and `NoConflicts` fail only on a known bad value; `CommitMatches` and
`RequiredChecksReported` fail closed.** `NotDraft` fails on a title that starts with `WIP:`, and `NoConflicts` on
`mergeable` false; nil passes each. `CommitMatches` passes an open pull request only when `ci_commit` is its `head`,
and `RequiredChecksReported` only when a `:required_checks` Fact of its `head` exists and each required check
reported. A missing Fact fails them, so an old saved row never lets CI of an older commit count for the head
(conductor#408). The GitHost Sensor gives both Facts at each read of an open pull request.
- Where: `not_draft.ex`, `commit_matches.ex`, `no_conflicts.ex`, `required_checks_reported.ex`.
- Check: unit test over the whole input (`lifecycle_checks_test.exs`). Why: one field each. `merge_gate_test.exs` checks the fail-closed side of `CommitMatches` and `RequiredChecksReported` for any Facts.

---

## 2. The CommandPicker and its names

### 2.1 `Conductor.Core.CommandNames` (`lib/conductor/core/command_names.ex`)

**Law 2.1.1. The list holds each name once, and `name!/1` is the identity on it and raises off it.**
- Where: `command_names.ex`; the list comes from the name that each module of `lib/conductor/commands/` declares
  (`Conductor.CommandFiles`, conductor#249), not from a list written by hand.
- Check: unit test over the whole input. Why: 13 atoms today (`command_names_test.exs` checks part of it);
  `Conductor.CommandFiles` fails the compile on a name that two modules declare, and `Conductor.Runtime.CommandModules`
  fails to compile when its modules differ from the list, which are the static checks.

### 2.2 `Conductor.Core.CommandPicker` (`lib/conductor/core/command_picker.ex`)

Three laws of `pick/1` have Lean proofs already (`test/laws/support/command_picker_laws.ex`): the merge names the
head and comes only from a Card in Review (Law 2.2.3); at most three Commands and no two of one kind; a move carries
the column of its Stage. The laws below add to them. `pick/2` lost its option `merge?` in conductor#408, so each law
states the path that production runs. Each law of `pick/1` takes `requires:` as the three do: a Stage of the four, a `fix` atom, a
fingerprint, a column and a head of nil or a binary, and failed commits as a list of binaries.

**Law 2.2.1. Every picked Command is well-formed.** For any Event of any kind, each Command that `pick/1`, `report/1`,
`post/1`, `redraw/1`, `stop/1` or `show/1` gives has a `command` in `CommandNames.all/0`, a `card` binary and a
`fingerprint` binary that starts with the `card` (or with `roadmap` for the redraw).
- Where: `command_picker.ex:88-184`.
- Check: property test. Why: six functions and five Event kinds; `redraw/1` calls the Roadmap, which uses `Enum`, so one
  property covers them all where a Lynx proof cannot.

**Law 2.2.2. Only a Card in Build gets the start of its Engineer, and every Card in Build gets it.** For any Event,
`pick/1` gives one `:start_engineer` if and only if `stage == :build`, with the fingerprint `<card>:start_engineer`.
- Where: `command_picker.ex:189-192`.
- Check: Lynx proof. Why: the start of an Engineer acts outside Conductor, the code is two clauses in the translated
  subset, and the proof joins the three in the same file at the cost of one theorem.

**Law 2.2.3. The merge names the head and comes only from a Card in Review.** For any Event, `pick/1` gives
`:merge_pull_request` if and only if `stage == :review`, `fix == :merge_pull_request` and the fingerprint is a binary;
the Command's `card`, `head` and fingerprint are the Event's.
- Where: `command_picker.ex`, the merge clause of `fix/1`.
- Check: Lynx proof, the law `merge_only_in_review_at_head` (conductor#408). Why: the merge is the one Command that
  cannot be undone, and the code is in the translated subset with no rewrite. Law 1.1.10 checks the walk that names
  the merge.

**Law 2.2.4. The code review runs only on a Card in Review or Build, once for each commit.** For any Event, `pick/1`
gives `:review_code` if and only if `stage` is `:review` or `:build`, `fix == :review_code` and the fingerprint is a
binary; then `head` and `fingerprint` of the Command are both that fingerprint. The walk names the review in Build only
for a request to run `CodeReviewPassed` again that sets a failed review aside
([conductor#473](https://git.dendral.net/dendral/conductor/issues/473)).
- Where: `command_picker.ex`, the two clauses of `fix/1` for `:review_code`.
- Check: Lynx proof. Why: the review spends a model call outside Conductor; one clause in the subset.

**Law 2.2.5. At most one Fresh Start, and its fingerprint names its cause.** For any Event, `pick/1` gives at most one
`:fresh_start`. With `stage == :build`, `fix == :fresh_start` and a binary fingerprint `c`, it is the review's, with
fingerprint `<card>:review-failed:<c>` and `review: c`. Else with `stage == :build` and two or more failed commits, it
is the red CI's, with fingerprint `<card>:fresh-start:<newest failed commit>`. Else there is none.
- Where: `command_picker.ex:218-230,248-263`.
- Check: Lynx proof. Why: a Fresh Start clears an Engineer's session (ADR 0015), the clauses are in the subset, and the
  existing "no two of one kind" law proves the "at most one" half already, so the proof is the "which one" half.
- Candidate bug (type-level): `List.last(failed)` is nil when the newest failed commit is nil, and `<>` raises. See
  Law 3.1.3 for the input; the GitHost Sensor gives no nil head today (`sensors/git_host.ex:101`).

**Law 2.2.6. TellEngineer and the Fresh Start of red CI never come together.** For any Event, `pick/1` gives
`:tell_engineer` only when the fix is `:tell_engineer`, the fingerprint is a binary and fewer than two commits failed;
so no Event gives both `:tell_engineer` and a `:fresh_start` of red CI.
- Where: `command_picker.ex:233-243,248-254`.
- Check: Lynx proof. Why: card-lifecycle.md "Red CI" rule 5 says it in words; the two guards are in the subset, and a
  proof keeps the two numbers (`< 2`, `[_, _ | _]`) from drifting apart.

**Law 2.2.7. A move goes forward only, to the column of the Stage, and never from or to a column of no Stage.** For any
Event, `pick/1` gives `:move_card` if and only if the Stage's rank is above the column's rank in `@columns`; the
Command carries `column_of(stage)` and the fingerprint `<card>:<stage>`.
- Where: `command_picker.ex:265-302`.
- Check: unit test over the whole input. Why: four Stages and six columns (the four, nil and one other string) make 24
  inputs; the existing Lynx law proves the carried column, and `command_picker_test.exs:55,117` list part of the 24.

**Law 2.2.8. Each email names an act that only the Owner can do.** For any `StopChanged` Event, `show/1` gives one
`:report_delay` with the Event's act and comment for `:delayed` whose ender is `owner` (fingerprint `<card>:act:<act>`,
once in 24 hours) and for `:not_acknowledged` (fingerprint `tech-lead:not-acknowledged:<time>`, once in 6 hours). No
other function of the CommandPicker gives a `:report_delay` (conductor#782). `show/1` gives no Command for a `:delayed`
of another ender, for `:shown` and for `:ended`: the Progress page shows the state of each Card (conductor#182), and the
TechLead's to-do list holds each other Delay (conductor#650).
- Where: `command_picker.ex`, `show/1`.
- Check: property test (`test/laws/each_email_names_an_act_of_the_owner_test.exs`), and a unit test over the whole input
  of `show/1`. Why: `show/1` is outside `pick/1`, so Lynx does not translate it.

**Law 2.2.9. Every end of a Card's work deletes its Linux user.** For any `WorkEnded` Event, whatever `why`,
`engineer?` and `found?` say, `stop/1` gives one `:stop_engineer` with the fingerprint `<card>:stop_engineer`. That
Command ends the Engineer when it runs and deletes the Card's user (conductor#478).
- Where: `command_picker.ex`, `stop/1`.
- Check: property test (`test/laws/every_work_end_deletes_the_user_test.exs`). Why: `stop/1` is outside `pick/1`, so
  Lynx does not translate it.

**Law 2.2.10. `redraw/1` gives a Command if and only if the drawn text differs.** For any `Dependencies` Fact,
`redraw/1` gives one `:redraw_roadmap` whose `text` is the rendered graph, unless `drawn` equals that text, when it
gives none; two Facts with the same cards and commit give the same fingerprint.
- Where: `command_picker.ex:132-140`, `roadmap.ex:61-66`.
- Check: property test. Why: it rests on the Roadmap's `render/1`, which uses `Enum`; the generator reuses the one of
  Law 7.1.1.

**Law 2.2.11. `unlabel/1` removes the label once for each end of an Engineer.** For any `EngineerEnded` Event,
`unlabel/1` gives one `:stop_engineer` with `label_only: true` and the fingerprint `<card>:engineer-ended:<ended>`; two
ends of one Card give two fingerprints.
- Where: `command_picker.ex`, `unlabel/1`.
- Check: unit test. Why: one clause; `command_picker_test.exs` has it.


**Law 2.2.12. A request to run a Check again runs its fix (`RunAgainRunsTheFix`).** For any Card state, a request to
run a Check again that is newer than that Check's saved result runs the Check's fix, keyed with the time of the
request, at each Stage where the Check stops the Card: its own Stage, and Build for `CodeReviewPassed`, whose failed
review stops the Card at `ReviewNotFailed`. While CI failed on two or more commits, the Fresh Start that replaces the
tell of red CI or of a stale Epic test runs ([conductor#473](https://git.dendral.net/dendral/conductor/issues/473)).
- Where: `lifecycle.ex`, `stop/4`; `events/check_ran_again.ex`; `command_picker.ex`, `fix/1` and `update/1`.
- Check: Lynx proof of the CommandPicker's part, the law `run_again_runs_the_fix`, over the table `stops/0` that the
  laws test compares with the Transitions; and a property test of the walk, its Events and the CommandPicker together,
  `test/laws/run_again_runs_the_fix_test.exs`. Why: a request that answers done and runs nothing left conductor#470
  stopped for 25 minutes; the walk uses `Enum`, so the property covers it, and Lean proves the picker for every Event.

**Law 2.2.13. One column order: `later?/2` follows the order of the Stages, and Events reads the same order
(`LaterFollowsTheStageOrder`).** For any two of the four Stages, `later?(stage, column_of(other))` is true if and only if
`stage` comes after `other` in Draft, Build, Review, Done. For any Stage and any column, `Events.behind?/2` gives what
`later?/2` gives ([conductor#525](https://git.dendral.net/dendral/conductor/issues/525)).
- Where: `command_picker.ex`, `later?/2` and `@columns`; `events.ex`, `behind?/2`.
- Check: Lynx proof of the law `later_follows_the_stage_order`, and a property test of `behind?/2` in
  `test/laws/command_picker_laws_test.exs`. Why: a second copy of the order in Events could drift from the move; Lynx
  translates `later?/2`, but not Events, so the property covers the call.
---

## 3. The Facts

### 3.1 `Conductor.Core.Facts` and `Conductor.Core.Facts.FailedCommits` (`lib/conductor/core/facts.ex`, `facts/failed_commits.ex`)

**Law 3.1.1. `put/2` changes its own key, the failed commits and the approval, and nothing else.** For any Facts and any
Fact, `put(facts, fact)` equals `facts` on every key but the Fact's own kind, `:failed_commits`, `:approved` and
`:withdrawn` (conductor#543).
- Where: `facts.ex:41-56`.
- Check: property test. Why: a put is `Map.put` and two helpers; the property over any Facts and any Fact is one
  `check all` and guards every later Fact kind that an Engineer adds.

**Law 3.1.2. A second put of the same Fact changes nothing.** For any Facts and any Fact,
`put(put(facts, fact), fact) == put(facts, fact)`.
- Where: `facts.ex:41-56`, `failed_commits.ex:20-31`.
- Check: property test. Why: the Sensors read the same Fact on every pass; a repeat must add no failed commit and no
  second approval (`failed_commits_test.exs:12` checks one repeat).

**Law 3.1.3. The failed commits are the distinct red heads of the current pull request, oldest first, and the key goes
when none failed.** For any sequence of `PullRequest` Facts put in turn: `failed_commits/1` holds each head once; a
head is in it only when a Fact with that `number`, that `head` and a `ci` of `failure` or `error` came since the last
change of `number`; the order is the order of first failure; `:failed_commits` is absent when the list is empty.
- Where: `failed_commits.ex:20-31`, `facts.ex:49-56`.
- Check: property test. Why: a fold over a generated sequence of Facts with few numbers and heads tries the resets and
  repeats that the four unit tests (`failed_commits_test.exs`) list one each.
- Candidate bug (type-level): a `PullRequest` with a `number`, `ci: "failure"` and `head: nil` puts nil in the list.
  Input: put `%PullRequest{card: "c#1", number: 1, head: "abc", ci: "failure"}`, then
  `%PullRequest{card: "c#1", number: 1, head: nil, ci: "failure"}`; `failed_commits/1` gives `["abc", nil]`, and
  `CommandPicker.pick/1` of a Build Event with those failed commits raises `ArgumentError` at
  `command_picker.ex:259`. The type `t:Conductor.Core.Facts.PullRequest.t/0` allows the nil head; the Sensor gives one
  only with `number: nil` today. The law's `requires:` or `record/2` should refuse a nil head.

### 3.2 `Conductor.Core.Facts.Card` (`lib/conductor/core/facts/card.ex`)

**Law 3.2.1. `irreversible?/1` is true if and only if the list holds `change/irreversible`.** Any other label, such as
`irreversible` without its scope, counts for nothing.
- Where: `card.ex:25-29`.
- Check: unit test over the whole input. Why: one string; `card_test.exs:20` has it, with the tool policy's name.

### 3.3 The Fact structs with no functions

`Clock`, `CodeReview`, `Column`, `Dependencies`, `DeployFailed`, `Engineer`, `Engineers` and `PullRequest`
(`lib/conductor/core/facts/*.ex`) hold a struct and a type each, and no function. They have no law of their own. The
laws that read them are in sections 1, 2, 4, 5 and 6. One static check holds for all: each struct's `@enforce_keys`
names its Card where the Fact belongs to one Card (`Card`, `CodeReview`, `Column`, `Engineer`, `PullRequest`), so no
Fact of no Card reaches the StateKeeper. Check: unit test over the whole input (eight modules).

---

## 4. The Events

### 4.1 `Conductor.Core.Events` (`lib/conductor/core/events.ex`)

**Law 4.1.1. At most one `CardChanged` for one update, and only on a change.** For any `saved`, `facts`, `before` and
`walk`: `of_update/5` gives one `CardChanged` if and only if `walk != before` or the failed commits differ; its
fields are the walk's `stage`, `fix` and `fingerprint`, the `:column` of `facts`, the head of its pull request and
its failed commits.
- Where: `events.ex:128-144`.
- Check: property test. Why: the Event is the CommandPicker's whole input; a property over generated pairs of Facts and
  walks checks every field against its source, and `walk != before` is a map comparison that Lynx does not translate.

**Law 4.1.2. Each `InputChanged` names one new change, and no change twice.** For any `saved` and `facts`: the
`InputChanged` Events of `of_update/5` are one for each change in `Approval.changes(facts) -- Approval.changes(saved)`;
their keys are distinct; with `saved == facts` there are none.
- Where: `events.ex:148-155`.
- Check: property test. Why: the list difference and the key with the time are three lines, but they decide whether the
  Owner reads a comment once or on every pass; a property over generated Card bodies and labels tries both.

**Law 4.1.3. `WorkEnded` comes once when the work ends, and once more when the Engineer of an ended Card appears.** For
any before and now: `of_work/3` gives none while the work goes on; one Event when the work goes from going on to
ended; one Event when the work is ended on both sides and `engineer?` goes from false to true; none otherwise.
`of_ending/4` and `of_engineer/5` call it with `ended/2`: `:done` for a walk in Done, `:off_board` for a column of nil,
and nil otherwise, in that order.
- Where: `events.ex:50-59,111-126`.
- Check: unit test over the whole input. Why: `work` is `{:done | :off_board | nil, boolean}`, so before and now make 36
  pairs; one test lists them all.

**Law 4.1.4. `behind?/2` and the CommandPicker's move agree.** For each Stage of the four and each column of the four,
nil or another string: `behind?(%{column: column}, %{stage: stage})` is true if and only if
`CommandPicker.pick(%CardChanged{card: c, stage: stage, column: column})` holds a `:move_card`.
- Where: `events.ex:75-93`, `command_picker.ex:76-81,280-302`.
- Check: unit test over the whole input. Why: two modules hold the same rank table by hand; 24 inputs.
- Candidate bug: `behind?/2` raises `FunctionClauseError` at `events.ex:89` for a Stage outside the four, where the
  CommandPicker gives no move (ADR 0023, point 5). Input: `Events.behind?(%{column: "Build"}, %{stage: :other})`. A
  saved walk holds a Stage of the four, so the StateKeeper does not hit it today. `behind?/2` should give false, as
  `later?/2` does.

**Law 4.1.5. `of_dependencies/2` gives one Event if and only if the Fact changed.**
- Where: `events.ex:102-103`.
- Check: unit test over the whole input. Why: two clauses, equal or not.

**Law 4.1.6. `EngineerEnded` comes when a running Engineer stops while the work goes on.** For any `was`, `now`,
Facts and walk: `EngineerEnded.of/4` gives one Event if and only if `was` is true, `now` is false and `ended?/2` gives
false; its `ended` is the ISO 8601 time of the Engineer's last state line, or `no-line`.
- Where: `engineer_ended.ex`, `of/4`, and `events.ex`, `ended?/2`.
- Check: unit test over the whole input. Why: two booleans and three kinds of work; `engineer_ended_test.exs` lists them.

### 4.2 `Conductor.Core.Events.ChecksRan` (`lib/conductor/core/events/checks_ran.ex`)

**Law 4.2.1. One `ChecksRan` when the head or the results of the posted Checks change, and none when they stay.** For
any before and now: `of/3` gives none when `posted/2` gives the same for both, none when the pull request has no head
or no Check after `DraftToBuild` ran, and one Event otherwise, whose `checks` are the Checks of `Lifecycle.ran/2` by
their last name with `pass` or `fail`, and whose `hash` is `Fingerprinter.hash(checks)`.
- Where: `checks_ran.ex:31-60`.
- Check: property test. Why: the Event posts a commit status outside Conductor, and its input is two walks' results;
  the generator of Law 1.1.8 gives them. A result of nil posts the text `nil` (`checks_ran.ex:53`); Law 1.1.8 keeps
  nil out when the results come from the same walk.

### 4.3 The Event structs with no functions

`CardChanged`, `DependenciesChanged`, `EngineerEnded`, `InputChanged`, `StopChanged` and `WorkEnded`
(`lib/conductor/core/events/*.ex`) hold a struct and a type each. They have no law of their own; sections 2 and 4.1 hold the laws that make and read them.

---

## 5. The Fingerprinter and the approval

### 5.1 `Conductor.Core.Fingerprinter` (`lib/conductor/core/fingerprinter.ex`)

**Law 5.1.1. The same value always gives the same hash, of the form `v1:` and 64 lower-case hex signs.**
- Where: `fingerprinter.ex:27-30`.
- Check: property test. Why: `:crypto` and Jason are outside Lynx's subset; the property over any JSON-shaped term is
  one `check all`.

**Law 5.1.2. The hash does not see the kind of line end, the spaces at the end of a line, or the order of a map's keys;
it sees every other change.** For any texts `a` and `b` that differ only in `\r\n` against `\n` or in spaces before a
line end, `hash(a) == hash(b)`; for any map, any order of its entries gives one hash; for any two values whose
canonical forms differ, the hashes differ (up to a collision of SHA-256).
- Where: `fingerprinter.ex:34-50`.
- Check: property test. Why: `fingerprinter_test.exs:52-69` lists one case each; the property tries generated texts
  with mixed line ends and nested maps. Note: `canonical/1` removes spaces only (`~r/ +$/m`); `Approval.story/1`
  removes spaces and tabs (`approval.ex:149`). Both hold as written; the two rules differ.

**Law 5.1.3. A Fact the Check does not name never changes its fingerprint; a change of a named Fact does.** For each
Check and any Facts: `fingerprint(check, facts) == fingerprint(check, Map.take(facts, check.facts()))`; and for any
change of a named Fact's value, the fingerprint changes. Two Checks that name the same Facts give two fingerprints.
- Where: `fingerprinter.ex:15-20`.
- Check: property test. Why: this law is what makes a saved result reusable (Law 1.1.2); `fingerprinter_test.exs:29-45`
  lists three inputs.

**Law 5.1.4. A named Fact of nil and an absent named Fact give one fingerprint.** For each Check and any Facts and name
in `check.facts()`: `fingerprint(check, Map.put(facts, name, nil)) == fingerprint(check, Map.delete(facts, name))`.
- Where: `fingerprinter.ex:19` (`Map.get`).
- Check: property test. Why: with Law 1.2.3 it says the walk may reuse one result for both; the catalog states it so
  card 135 tests the pair together.

### 5.2 `Conductor.Core.Approval` (`lib/conductor/core/approval.ex`)

**Law 5.2.1. `approve/1` is idempotent and changes only `:approved` and `:withdrawn`.** For any Facts,
`approve(approve(facts)) == approve(facts)`, and `approve(facts)` equals `facts` on every key but `:approved` and
`:withdrawn`, the key of the approval marker that a read in Draft or off the Board withdrew (conductor#543).
- Where: `approval.ex:44-52`.
- Check: property test. Why: four clauses on a map; `Facts.put/2` calls it after every Fact, so the law must hold for
  any Facts shape, which a generator gives and four unit tests do not.

**Law 5.2.2. The approval is the Card as it stood at the move, and it stays while the column stays past Draft.** For any
Facts: after `approve/1`, `:approved` is present if and only if the column is past Draft and either `:approved` was
present, `:card` is present, or an approval marker counts. A counting approval marker gives it (conductor#543). Else,
when `:approved` was present and the column stays past Draft, it is unchanged, whatever the new `:card`. The one
exception: an approval of a marker goes when the Card has no counting marker any more (Law 5.2.7). A column of Draft
or nil removes it, and withdraws the newest approval marker.
- Where: `approval.ex:25,44-52`.
- Check: property test. Why: the approval is the Owner's first approval; a sequence of generated Column and Card Facts
  through `Facts.put/2` tries each order (`approval_test.exs:42-75` lists four).

**Law 5.2.3. `changes/1` is empty before the move and when nothing changed, and names each change once by a stable
key.** For any Facts without `:approved` or without `:approval_marker`, `changes(facts) == []`. For any Facts whose
approval has no marker key yet, `changes(facts)` is the one approval, keyed `approved:<move>` (conductor#543). For any
Facts whose approval equals the inputs of `:card` and a pull request that changes no locked file the Card did not name,
`changes(facts) == []`. For any Facts, the keys of `changes(facts)` are distinct, each `input` is `:approved`,
`:story`, `:label` or `:locked_file`, and each `text` holds the marker
`<!-- approved-input-changed input=<input> key=<key>`.
- Where: `approval.ex:60-65,136-144`.
- Check: property test. Why: `InputChanged.of/3` drops each key that a change marker holds, so a repeat key would
  comment twice and a changing key would comment on every pass.

**Law 5.2.4. The Story change sees the gherkin fence only, and not its line ends or trailing spaces.** For any body `b`
and any `b2` that differs from `b` outside the `### Story` fence, or only in `\r\n` against `\n` or in spaces and tabs
before a line end, `story_change/2` gives none; a change inside the fence gives one, with key `story:<12 hex>`.
- Where: `approval.ex:67-79,148-158`.
- Check: property test. Why: the Regex over generated bodies with and without a fence, with mixed line ends, is what
  `approval_test.exs:82-96` lists one of each.

**Law 5.2.5. The label change follows `Card.irreversible?/1` on both sides.** For any approved and current Cards:
`label_change/2` is empty when `irreversible?` agrees on both; one change with key `label:irreversible` when it went
false to true; one with `label:reversible` when true to false.
- Where: `approval.ex:81-104`.
- Check: unit test over the whole input. Why: four pairs of booleans; `approval_test.exs:97-117` has three.

**Law 5.2.6. A locked file gives one change if and only if the pull request changes it and the approved text does not
name it.** For any approved Card of repo `r`, any list of files and any body: the changes are one for each file in
both `pull_request.files` and the locked list of `r` (its own list, else the app template's) whose path is not a
substring of the approved body; the key is `locked_file:<path>`; a pull request of nil gives none.
- Where: `approval.ex:106-134`.
- Check: property test. Why: three filters and two lists from config; a generator of file lists with and without the
  locked names, and bodies with and without them, covers what `approval_test.exs:118-163` lists.

**Law 5.2.7. An approval ends at each move to Draft, also over a restart.** For any order of the Owner's moves and
grants, Conductor's own moves, its reads and its restarts: `Reversible` passes an Irreversible Card only with a grant
of its merge that is newer than the last move of the Card to Draft. A grant of an approval that counts still passes
after a restart, while the Owner moves the Card no more
([conductor#740](https://git.dendral.net/dendral/conductor/issues/740)).
- Where: `approval.ex`, `marker/3` and `approve/1`.
- Check: property test (`test/laws/lifecycle_laws_test.exs`). Why: the rule spans many reads and restarts in any order,
  and Lynx does not translate `Enum` and `Regex`.

**Law 5.2.8. Once Irreversible, the Owner approves the merge.** For any order of label changes by any account, the
Owner's moves, Conductor's reads and its restarts: `Reversible` gives Wait to a Card that had the label
`change/irreversible` once and has no grant of its merge, and Pass to a Card that never had it
([conductor#759](https://git.dendral.net/dendral/conductor/issues/759)).
- Where: `approval.ex`, `irreversible?/1` and `marker/3`; `reversible.ex`.
- Check: property test (`test/laws/lifecycle_laws_test.exs`). Why: the rule spans many reads and restarts in any order,
  and Lynx does not translate `Enum` and `Regex`.

---

## 6. The code review

### 6.1 `Conductor.Core.CodeReview` (`lib/conductor/core/code_review.ex`)

**Law 6.1.1. The round is the number of earlier reviews plus one, and the verdict follows the blocking set and the
round.** For any answer, items, diff and history: `round == length(history) + 1`; `verdict == "pass"` if and only if
`blocking == []`; `"stop"` if and only if `blocking != []` and `round > 2`; `"fail"` otherwise.
- Where: `code_review.ex:27,66-76,102-104`.
- Check: property test. Why: the property at `code_review_test.exs:219` asserts the round already; the verdict table
  joins it in the same `check all`.

**Law 6.1.2. A row blocks only when it is a verified Fail row of the checklist.** For any inputs: `blocking` is a subset
of the keys of `rows` whose `result` is `"Fail"`, whose `quote` (spaces squeezed) is non-empty and inside the text of
their own checklist row, and whose `where` is a line of `Diff.lines(diff)`; `blocks?` of each row is `key in blocking`;
a `Pass` row never blocks.
- Where: `code_review.ex:70,89-95`.
- Check: property test. Why: the citation check is the rule that keeps a Reviewer's hallucinated row from blocking a
  merge; the unit tests (`code_review_test.exs:138-178`) list four rows, and a generator of quotes inside and outside
  the text, and lines inside and outside the diff, tries the corners.

**Law 6.1.3. The blocking set can only shrink.** For any history with a last review `r`: `blocking` is a subset of
`r.blocking`; with no history it is every verified Fail row.
- Where: `code_review.ex:99-100`.
- Check: property test. Why: it exists (`code_review_test.exs:219-269`); card 135 keeps it.
- Candidate bug (design): once a review of the Card passed, no later review of the Card can block, whatever the new
  commit holds, since the set shrinks from `[]`. Input: `history = [%Facts.CodeReview{verdict: "pass", blocking: []}]`
  and an answer with a verified Fail row; `judge/4` gives `verdict: "pass", blocking: []`. The Engineer pushes after a
  pass when an Irreversible Card waits on the Owner's merge (`Reversible`), or when the Owner asks for a change by hand.
  The decision record ([code review never loops](../decisions/20261204205500-code-review-never-loops.md)) says the set
  shrinks across rounds; it does not say across commits after a pass. The Owner decides whether a pass resets the set
  for a new commit.

**Law 6.1.4. The rows are the checklist's rows with a Pass or a Fail, each key once, in the answer's order.** For any
inputs: each row's `key` is a key of `items`, its `result` is `"Pass"` or `"Fail"`, no key repeats, and the order is
the order of the first row of each key in the answer. The Score is the first `SCORE` row's result and reason, or
`{"none", ...}`.
- Where: `code_review.ex:80-86,106-107`.
- Check: property test. Why: the filters are three lines, but the comment the Owner reads is their output; generated
  answers with repeats and foreign keys cost one generator.
- Candidate bug: a repeated key keeps its first row even when that row's result is not Pass or Fail, and the later valid
  row goes. Input: the answer `| DOD 1 | Maybe | | | |` then `| DOD 1 | Fail | <quote> | lib/a.ex:2 | r |` gives
  `rows: []`. Swap `Enum.uniq_by` and the Pass or Fail filter at `code_review.ex:82-85` to keep the first valid row.

**Law 6.1.5. `inputs/1` changes with each input.** For any keyword list, a change of any value gives a new fingerprint,
and the order of the keys does not count.
- Where: `code_review.ex:53`.
- Check: unit test over the whole input. Why: five named inputs; `code_review_test.exs:299` has it, and Law 5.1.2
  proves the hash.

### 6.2 `Conductor.Core.CodeReview.Answer` (`lib/conductor/core/code_review/answer.ex`)

**Law 6.2.1. `rows/1` reads each table line once, skips the header and the rule line, and never raises.** For any text:
`rows/1` gives one row for each line that starts with `|` after trimming and has two or more cells whose first is not
`Row`, empty or `---...`; the `quote` has no outer `"` or backtick; the `reason` joins the cells after `where` with a
space; a line with fewer than two cells gives no row.
- Where: `answer.ex:19-37`.
- Check: property test. Why: a Reviewer's text is any text; a generator of lines with 0 to 7 cells, with and without the
  closing `|`, tries what no unit test lists. Note: `cells/1` drops the last cell of a line with no closing `|`
  (`answer.ex:28`), so `| k | Fail | q | w | reason` loses its reason; a Markdown table has the closing `|`.

### 6.3 `Conductor.Core.CodeReview.Checklist` (`lib/conductor/core/code_review/checklist.ex`)

**Law 6.3.1. The checklist keys are distinct and each item has a non-empty text.** For any spec and sections:
`items/2` gives keys `DOD 1..n`, `SCENARIO 1..m` and one `RULE <path>#<anchor>` for each rule whose section is a
binary, in that order, with no repeat and no empty text.
- Where: `checklist.ex:89-99`.
- Check: property test. Why: the keys are what a Fail row must match word for word; a generated spec with 0 to 5 bullet
  lines and 0 to 5 scenarios checks the numbering.

**Law 6.3.2. `section/2` gives the heading and its body up to the next heading of the same or a higher level, or nil.**
For any text and anchor: the result is nil when no heading line's anchor equals `anchor`; else it starts with that
heading line and holds no later line that is a heading of a level at or above it.
- Where: `checklist.ex:43-82`.
- Check: property test. Why: the anchor rule copies Gitea's by hand; a generator of headings of levels 1 to 4 with
  punctuation tries what three unit tests do not.
- Candidate bug (low): a line that starts with `#` inside a code fence counts as a heading, so the section ends early.
  Input: `section("## A\ntext\n```\n# not a heading\n```\nmore\n## B\n", "a")` gives `"## A\ntext\n```"`. The three
  rule sections of `@rules` hold no such fence today.

**Law 6.3.3. The DOD lines are the bullets under one heading, and the scenarios are each `Scenario:` block.** For any
spec: `dod_lines/1` gives the `- ` or `* ` lines after the first `### Success Criteria` or `### Definition of Done`
line up to the next `### ` line; `scenarios/1` gives each block from a `Scenario:` or `Scenario Outline:` line to the
next one or to a fence end, trimmed, with empty lines removed.
- Where: `checklist.ex:22,102-123`.
- Check: property test. Why: two Regexes over a Card body; a generator that builds a body from the Card template with
  generated bullets and scenarios, and reads them back, is the cheapest proof that the review sees every line.

### 6.4 `Conductor.Core.CodeReview.Comment` (`lib/conductor/core/code_review/comment.ex`)

**Law 6.4.1. The marker round-trips.** For any result, commit and inputs with checklist-shaped keys (no comma, no
space-`verdict=`): `reviews(card, [text(result, commit, inputs)])` gives one review whose `commit`, `round`,
`blocking` and `verdict` equal the result's, and its `again` names the time that `text/4` got, or nil
([conductor#473](https://git.dendral.net/dendral/conductor/issues/473)). A comment with no marker gives none, and
comments keep their order.
- Where: `comment.ex:11,15-33,61-71`.
- Check: property test. Why: the marker is the saved form of a review that the GitHost Sensor reads back; a change to
  either side that breaks the other is the classic drift, and `code_review_test.exs:273` lists one marker.

**Law 6.4.2. The comment holds each row once, with `blocks` only on a blocking Fail row, and no cell holds `|`.** For
any result: the table has one line for each row and one `SCORE` line; the `Blocks` cell is `blocks` when
`result == "Fail"` and `blocks?`, `advice` for another Fail, else empty; every `|` of a cell's text is `/`.
- Where: `comment.ex:18-27,35-40`.
- Check: property test. Why: a `|` in a quote would break the table the Owner reads; generated quotes with `|` cost one
  generator.

### 6.5 `Conductor.Core.CodeReview.Diff` (`lib/conductor/core/code_review/diff.ex`)

**Law 6.5.1. `lines/1` numbers the new side.** For any unified diff: each element is `<file>:<n>` with `n >= 1`; the
lines of one hunk are consecutive from the hunk's `+<start>`; a `-` line adds nothing and advances nothing; a file
header `+++ /dev/null` adds nothing until the next `+++ ` header; a line before any header adds nothing.
- Where: `diff.ex:9-35`.
- Check: property test. Why: a generated diff from a generated pair of files, with `String.myers_difference/2` to write
  the hunks, gives the ground truth for free; the unit test at `code_review_test.exs:130` has one diff.
- Candidate bug (low): an empty line inside a hunk (`""`, not `" "`) advances nothing, so each later line of the hunk
  is one short. Input: `lines("+++ b/a.ex\n@@ -1,3 +1,3 @@\n a\n\n+c\n")` gives `a.ex:1` and `a.ex:2`, where `+c` is
  line 3. Git and the Gitea diff write the context line as `" "`. Also an added line whose text starts with `++ ` reads
  as a file header: `lines("+++ b/a.ex\n@@ -1,2 +1,2 @@\n a\n+++ x\n+c\n")` gives `a.ex:1` only.

---

## 7. The Stops and the to-do list

### 7.1 `Conductor.Core.Stops` (`lib/conductor/core/stops.ex`)

**Law 7.1.1. Every Cause that a Stop can start with has words and a budget entry.** For each cause in `@causes`:
`words(cause)` gives a binary, and `@budgets` holds the key (a budget or nil). And `cause/2` gives only a cause of
`@causes` or nil, for any view.
- Where: `stops.ex:38,45-53,56-64,173`.
- Check: unit test over the whole input. Why: eight fixed strings in three tables; `stops_test.exs:302` lists six of
  them.
- **Candidate bug (confirmed, production path):** `pull-request-unlinked` is in `@causes` and in a Rule
  (`stops.ex:224`) but not in `@words` nor in `@budgets`. Input: an open Stop
  `%{card: "c#1", cause: "pull-request-unlinked", began_at: <now minus 120 s>}`; `notices(open, [], now)` gives
  `[:shown]`, then `label(:shown, open)` raises `KeyError` at `stops.ex:173`, in the StopRecorder's pass
  (`runtime/state_keeper/stop_recorder.ex:139`). `ToDo.for_role([open], :tech_lead, now)` raises the same `KeyError`
  (`to_do.ex:108`). And `time_left/2` gives nil, so the Stop never becomes a Delay, which the module's doc reserves for
  `session-not-ended`. The fix adds the two entries; card 135 decides the budget with the Owner (card 160 names the
  Stop as one that "tells the watch").

**Law 7.1.2. `changes/3` gives nothing, or one end followed by at most one start, and the start follows the end at the
same time.** For any open Stop or nil, any view and any `now`: the result is `[]`, `[{:start, s}]` (only with no open
Stop), `[{:end, t, by}]` or `[{:end, t, by}, {:start, s}]` with `s.began_at == t`; a start's `cause` is in `@causes`;
with an open Stop, the result is `[]` if and only if the Cause stays and no later start time is known. A `ci-running`
Stop that CI can still end belongs to one push (conductor#747): with no newer push it also stays while the Engineer
works, and after a newer push the next `s.began_at` can be later than `t`, the time of the push.
- Where: `stops.ex:117-134,241-253`.
- Check: property test. Why: the StateKeeper writes these changes to the `stops` table, and a second start or a start
  that precedes its end would break the one-open-Stop index; a generator of views (Stage, hooks, CI, times around
  `now`) tries the orders that 14 unit tests list one each.

**Law 7.1.3. The first Rule that matches gives the Cause.** For any view: a running session of a closed Card gives
`session-not-ended` before any other Rule; a Card held in Draft gives `blocked` for an open blocker, then
`spec-invalid` for a broken rule (conductor#122, conductor#199); a Card outside Build and Review gives nil otherwise;
then
`conductor-error`; then `owner-decision` for a spent review in Review; then `merge-not-run` for a green pull request
in Review from 10 minutes on, else nil; then an Engineer with no hook gives nil; a working hook nil, an asking hook
`owner-decision`; then the idle rules in order: an asking last message, `pull-request-unlinked` in Build,
`ci-running` for a required check with no status in Build (conductor#122), `ci-running`, `ci-failed`, `no-reason`.
- Where: `stops.ex:193-227`.
- Check: property test. Why: the Rules are an ordered `cond` over seven fields; the property re-states the table as a
  reference function and compares on generated views, so a new Rule in the wrong place fails at once.

**Law 7.1.3a. The Rules give each new state its waiter (conductor#794).** For each Check of `BuildToReview` and
`ReviewToDone`, and each result that stops a walk: when `Known.waits_on/2` gives `no-reason`, a Command of Conductor or
the next read of the GitHost Sensor ends the wait. `NotDraft`, and `NoShortcuts` with Fail, give `tech-lead-decision`:
only the Engineer ends them.
- Where: `stops/known.ex`, `waits_on/2`; `stops/engineer_acts.ex`, `act/2`.
- Check: unit test over the whole input (`stops_laws_test.exs`). Why: the Checks and their results are a small fixed
  list, and a new Check fails the test until it names its waiter.

**Law 7.1.4. A notice is `:ended` only with an end, `:delayed` at most once per Stop, and `:shown` from 2 minutes on.**
For any open Stop, changes and `now`: `notices/3` is `[]` with no open Stop; with an end it is `[:ended]` if and only if
the Stop was shown at the end time or has `delayed_at`; with no change it holds `:shown` if and only if 120 seconds
passed since `began_at`, and `:delayed` if and only if `time_left <= 0` and `delayed_at` is nil.
- Where: `stops.ex:143-168,189`.
- Check: property test. Why: the CommandPicker turns each notice into a Command the Owner sees; a generator of times
  around the two thresholds and the budget of each Cause tries the boundaries.

**Law 7.1.5. `time_left/2` is the budget minus the age, or nil for a Cause with no budget.**
- Where: `stops.ex:164-168`.
- Check: unit test over the whole input. Why: one subtraction per Cause; `stops_test.exs:302-321` has it.

**Law 7.1.6. The text of a Stop is at most 4,000 signs, and the unlinked text names the pull request and the Card.**
For any view, `start/3` gives a `text` of nil or of at most `@text_length` graphemes; for `pull-request-unlinked` it
holds `##<pull>` and `Closes #<number>`.
- Where: `stops.ex:70,256-264`.
- Check: unit test over the whole input. Why: a slice and one format string; `stops_test.exs:274` has the slice.

**Law 7.1.7. `ended_by/3` names who ended the Stop.** For any open Stop, next Cause and view: a prompt gives its sender,
but not for a wait on CI, which gives `ci` (conductor#747); a tool after an asking Stop gives `owner`; a closed Card gives `card-closed`, or `session-ended` for a
`session-not-ended` Stop; a Cause that CI, the Build queue or Conductor ends gives that ender (`Known.ender/2`,
conductor#536); a tool otherwise gives `engineer`; an Engineer whose time moved past the start gives `engineer`; else
`card-changed`.
- Where: `stops.ex:269-285`.
- Check: property test. Why: six clauses over four fields; `stops_test.exs:212-272` lists one each.
- Candidate bug (low): a prompt whose state line has no sender gives `ended_by` nil, where the type says a binary.
  Input: an open `no-reason` Stop, and a view whose Engineer has `hook: "UserPromptSubmit"` and `from: nil`;
  `changes/3` gives `[{:end, at, nil}]`. The hook writes `from` on each prompt today.

**Law 7.1.8. `merge_budget/1` is the 90th percentile of the newest 100 waits.** For any list of waits: fewer than 20
give 600; else the result is the value of rank `ceil(0.9 * n)` of the newest `n = min(100, length)` waits in order,
at least 1. (`asks?/1` of the earlier law went with conductor#94.)
- Where: `stops.ex`, `merge_budget/1`.
- Check: property test. Why: a rank over any list; generated lists of 19, 20, 100 and 150 waits keep the bounds honest.

### 7.2 `Conductor.Core.ToDo` (`lib/conductor/core/to_do.ex`)

**Law 7.2.1. The two lists partition the open Stops.** For any open Stops and `now`: each Stop is in exactly one of
`for_role(open, :owner, now)` and `for_role(open, :tech_lead, now)`; the Owner's list is the Stops with `delayed_at`,
oldest `began_at` first; the TechLead's list is the rest, least `time_left` first, nil last; each item's `waits_on` is
`Stops.words(cause)` and its `time_left` is `Stops.time_left(stop, now)`.
- Where: `to_do.ex:87-113`.
- Check: property test. Why: two filters and two sorts; the partition and the sort order over generated Stops of every
  Cause is one `check all`, and it trips on Law 7.1.1's missing words at once.

**Law 7.2.2. The failed Deploy is one item for the TechLead, redacted, and none for the Owner.** For any `DeployFailed`
and role: `deploy/2` gives `[]` when `commit` is nil or the role is `:owner`; else one item whose `error` and
`log_tail` equal `Redact.redact/1` of the Fact's (with `""` for nil).
- Where: `to_do.ex:70-83`.
- Check: unit test over the whole input. Why: two booleans; the doctest and `to_do_test.exs:65-99` have it, and Law 9.1
  proves the redaction.

---

## 8. The roadmap

### 8.1 `Conductor.Core.Roadmap` (`lib/conductor/core/roadmap.ex`)

The graph is private (`graph/1`); the laws read it through `redraw/1` with `drawn: ""`, or card 135 makes `graph/1`
public for the tests only if the Owner agrees (the unused-code check then needs a caller in `lib/`; the doc of
`redraw/1` says the text holds the layers, the chain and the cycles, so the laws can read the text instead).

**Law 8.1.1. Each open Card is in exactly one place: a layer, a cycle, or waiting on a cycle.** For any cards map: every
key is in exactly one layer of `layers`, or in `unplaced`; `cycles` are disjoint subsets of `unplaced`; each unplaced
Card not in a cycle has a path of edges from a cycle.
- Where: `roadmap.ex:38-53,83-111`.
- Check: property test. Why: the layer pass and the cycle search are two recursions over `Enum`; a generator of random
  graphs of 0 to 12 Cards with random blockers, including closed blockers and self-loops, is the cheapest proof.

**Law 8.1.2. A Card's layer is one more than the latest layer of its blockers, and layer 0 waits on no open Card.** For
any cards map and any placed Card: its layer equals `max(layers of its open blockers) + 1`, or 0 with none.
- Where: `roadmap.ex:83-92`.
- Check: property test. Why: the same generator as Law 8.1.1 checks the definition against the result.

**Law 8.1.3. The longest chain has one Card per layer, each waiting on the one before.** For any cards map with placed
Cards: `length(chain) == length(layers)`, `Enum.at(chain, i)` is in layer `i`, and each consecutive pair is an edge.
- Where: `roadmap.ex:115-127`.
- Check: property test. Why: `back/4` picks the first blocker of layer `n - 1` in sorted order; the property proves one
  exists for every graph.

**Law 8.1.4. Edges join open Cards only, once each; a blocker that is no open Card has no arrow.**
- Where: `roadmap.ex:69-76`.
- Check: property test. Why: part of the same `check all` as Law 8.1.1 (`roadmap_test.exs:68` lists one closed Card).

**Law 8.1.5. `redraw/1` is `:drawn` if and only if `drawn` equals the rendered text, and the text is a function of the
cards alone.** For any `Dependencies` Fact: `redraw(%{fact | drawn: text}) == :drawn` where `{text, _} = redraw(fact)`
with `drawn: ""`; two Facts with equal `cards` render one text; the fingerprint changes with `commit`.
- Where: `roadmap.ex:61-66`.
- Check: property test. Why: a redraw writes a file to the Git host; the Command must stop when the file is current.

**Law 8.1.6. Cards sort by repo, then by number as a number.** For any list of names `<repo>#<n>`, `sort/1` orders by
`{repo, n}`, so `conductor#9` comes before `conductor#10`.
- Where: `roadmap.ex:207-214`.
- Check: property test. Why: one `sort_by`, but every list of the text uses it. Precondition: each name holds `#` and a
  number; `key/1` raises `MatchError` on `"nohash"` and `ArgumentError` on `"repo#x"`. The GitHost Sensor names each
  Card so (`roadmap.ex:210`), so the law's generator does too.

---

## 9. The helpers

### 9.1 `Conductor.Core.Helpers.Redact` (`lib/conductor/core/helpers/redact.ex`)

**Law 9.1.1. `redact/1` is idempotent, and a text with no secret form is unchanged.** For any text,
`redact(redact(text)) == redact(text)`; for any text with no `Bearer`, `Basic`, `Authorization`, secret word before
`=`, `:` or `=>`, or `://user:password@`, `redact(text) == text`.
- Where: `rules/0` and `redact/1` of `redact.ex`.
- Check: property test, `test/conductor/core/helpers/redact_test.exs`. Why: four Regexes in a reduce; the lookaheads of
  the rules are what make it idempotent, and generated texts find a form that re-redacts the mask.

**Law 9.1.2. The secret value of each form is gone from the result.** For any secret value `s` of the signs each form
allows, and any surrounding text: `redact/1` of the text with `Bearer s`, `Basic s`, `Authorization: s`,
`Authorization: token s`, `{"authorization", "s"}`, `TOKEN=s`, `"api_key": "s"`, `%{"token" => "s"}`, `?token=s` or
`https://u:s@h/` does not contain `s`, and the text around it is unchanged.
- Where: `rules/0` of `redact.ex`.
- Check: property test, `test/conductor/core/helpers/redact_test.exs`. Why: the Owner reads the result in the
  to-do list; a generator of values from each rule's own sign class is the proof that no value of that class leaks (the five doctests list one each).
- A quote of these forms can have backslashes before it, and a value in quotes can hold an escaped quote (conductor#756).
- Limit, not a bug: a value with a sign the form does not allow is cut at that sign: `redact("TOKEN=ab,cd;ef&gh")`
  gives `"TOKEN=[REDACTED],cd;ef&gh"`. The doc says a secret of no listed form stays; the law's generator uses the
  rule's class.
- Limit, not a bug: a whole reference to another variable after a secret name, `$NAME` or `${NAME}`, is no value, so
  it stays (conductor#518). A value that only starts with `$`, such as `$2b$12$...`, is still gone. Check:
  `test/conductor/core/helpers/redact_test.exs`.

---

## 10. `Conductor.Core` itself (`lib/conductor/core_modules.ex`)

The module lists what Core exports, and holds no function. Its one law is static: each module of `lib/conductor/core/`
that another group calls is in `exports`, and Core declares no dependency on another group. The Boundary compiler
checks it on each build (`guides/architecture/boundary.md`), so card 135 adds no test.

## 11. The candidate bugs, with their inputs

Each one reproduced on `origin/master` at `9dbe916` with `MIX_ENV=test mix run`. The first is the one that matters.

| # | Law | Input | What happens | Weight |
| --- | --- | --- | --- | --- |
| 1 | 7.1.1 | An open Stop with `cause: "pull-request-unlinked"` that lasted 120 seconds | `Stops.label(:shown, open)` raises `KeyError` (`stops.ex:173`); `ToDo.for_role/3` for the TechLead raises the same; `time_left/2` is nil, so it never becomes a Delay | Production: every unlinked pull request that stands 2 minutes |
| 2 | 6.1.3 | `history = [a review with verdict "pass"]`, then an answer with a verified Fail row | `judge/4` gives `pass`; no later review of the Card can block | Design question for the Owner |
| 3 | 6.1.4 | `\| DOD 1 \| Maybe \| \| \| \|` then `\| DOD 1 \| Fail \| <quote> \| lib/a.ex:2 \| r \|` | `rows: []`: the valid row goes | Low; the Reviewer's prompt asks for one row per key |
| 4 | 3.1.3, 2.2.5 | Two `PullRequest` Facts of number 1 with `ci: "failure"`, heads `"abc"` then nil | `failed_commits/1` is `["abc", nil]`; `pick/1` of a Build Event raises `ArgumentError` (`command_picker.ex:259`) | Type-level; the Sensor gives no nil head with a number today |
| 5 | 4.1.4 | `Events.behind?(%{column: "Build"}, %{stage: :other})` | `FunctionClauseError` (`events.ex:89`), where `CommandPicker.pick/1` gives no move | Type-level; a saved walk holds a Stage of the four |
| 6 | 6.3.2 | `section("## A\ntext\n```\n# x\n```\nmore\n## B\n", "a")` | `"## A\ntext\n```"`: the fenced `#` ends the section | Low; no rule section holds such a fence |
| 7 | 6.5.1 | A hunk with an empty context line `""`, or an added line that starts with `++ ` | Later line numbers are one short; or the rest of the hunk goes | Low; Git writes `" "`, and the form is rare |
| 8 | 7.1.7 | A prompt whose state line has `from: nil` | The Stop's `ended_by` is nil, not a binary | Low; the hook writes `from` |

Card 135 fixes 1 in its first pull request (two map entries and a budget the Owner picks), fixes 3, 5 and 8 where the
fix is one clause, and puts 2, 4, 6 and 7 under "For the Owner".
