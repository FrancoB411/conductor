# The Laws of Conductor's Core

This catalog writes down each law of `Conductor.Core` (`lib/conductor/core/`), where it lives in the code, and the one
check that proves it at the lowest cost. Card 135 builds the checks from it, split into Cards by module group. The
Owner reviews the catalog first ([card 137](http://127.0.0.1:3000/dendral/conductor/issues/137)). It reads the code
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
otherwise. Only `Conductor.Core.CommandPicker.pick/2` and the functions it calls are in the subset today, so only
CommandPicker laws take a Lynx proof. The 30-day trial of [card 64](http://127.0.0.1:3000/dendral/conductor/issues/64)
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

**Law 1.1.1. The same Facts and saved results always give the same walk.** `walk(card, facts, saved)` called twice
gives the same result, for any Facts and any saved results.
- Where: `lifecycle.ex:52-76`.
- Check: property test. Why: the walk uses `Enum.reduce_while`, which Lynx does not translate; the unit test
  `lifecycle_test.exs:171` checks one input.

**Law 1.1.2. Saved results never change the Stage.** For any Facts: `{result, results} = walk(card, facts, %{})`, then
`walk(card, facts, results) == {result, results}`. And for any saved results whose fingerprints do not match the
Facts, the walk gives the same result as with none.
- Where: `lifecycle.ex:112-128` (`first_fail/3`).
- Check: property test. Why: the reuse of a saved result is the one place where a stale result could change a Stage; a
  generated saved map with random fingerprints tries many stale shapes, which no unit test lists.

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

**Law 1.1.6. No fingerprint without a fix.** For any Facts, `result.fix == nil` implies `result.fingerprint == nil`.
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

### 1.3 The Transitions (`lib/conductor/core/lifecycle/transitions/`)

**Law 1.3.1. The three Transitions go Draft, Build, Review, in that order, and each Check list holds each Check once.**
`DraftToBuild.from() == :draft`, `BuildToReview.from() == :build`, `ReviewToDone.from() == :review`; each `checks/0`
has no repeat; each Check module implements `CheckTemplate`.
- Where: `draft_to_build.ex:9,13`, `build_to_review.ex:12,19`, `review_to_done.ex:12,18`, `lifecycle.ex:38`.
- Check: unit test over the whole input. Why: three fixed lists.

**Law 1.3.2. The merge comes last, after `Reversible`; the code review comes after CI.** In `ReviewToDone.checks/0`,
`CIGreen` comes before `CodeReviewPassed`, `CodeReviewPassed` before `Reversible`, and `PullRequestMerged` is last.
In `BuildToReview.checks/0`, `CIEnded` comes before `CIGreen`. `CheckTemplate.order/1` keeps these orders, since
`PullRequestMerged` and `Reversible` both wait on outside work and `CodeReviewPassed` does too.
- Where: `review_to_done.ex:18`, `build_to_review.ex:19`, `check_template.ex:27-30`.
- Check: unit test over the whole input. Why: a fixed list; the order is the design of the two approvals
  ([card-lifecycle.md](../../guides/architecture/card-lifecycle.md), "The Owner's Two Approvals").

### 1.4 The Checks (`lib/conductor/core/lifecycle/checks/`)

Each Check is a pattern match on a map. Its truth table has unit tests (`lifecycle_checks_test.exs`,
`ci_ended_test.exs`, `lifecycle_test.exs`). The laws below are the ones that hold between Checks, for any Facts.

**Law 1.4.1. A merged pull request passes every Check that reads it, but `CIEnded`, `CIGreen` and `PullRequestOpen`.**
For any Facts with `pull_request.merged == true`: `PullRequestMerged`, `Reversible`, `CodeReviewPassed` and
`ReviewNotFailed` give `:pass`.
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

**Law 1.4.5. `MovedIntoBuild` and `Approval.approve/1` agree on the moved columns.** For any column value `c`:
`MovedIntoBuild.check(%{column: c}) == :pass` if and only if `Approval.approve(%{card: card, column: c})` holds
`:approved`.
- Where: `moved_into_build.ex:11`, `approval.ex:25,49`.
- Check: unit test over the whole input. Why: two modules hold the same list `["Build", "Review", "Done"]` by hand;
  the test lists the four columns, nil and one other string.

