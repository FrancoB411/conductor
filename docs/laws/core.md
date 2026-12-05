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

---

## 2. The CommandPicker and its names

### 2.1 `Conductor.Core.CommandNames` (`lib/conductor/core/command_names.ex`)

**Law 2.1.1. The list holds each name once, and `name!/1` is the identity on it and raises off it.**
- Where: `command_names.ex:9-23,34`.
- Check: unit test over the whole input. Why: one fixed list of 13 atoms (`command_names_test.exs` checks part of it);
  `Conductor.Runtime.CommandModules` fails to compile when its map differs from the list, which is the static check.

### 2.2 `Conductor.Core.CommandPicker` (`lib/conductor/core/command_picker.ex`)

Three laws of `pick/2` have Lean proofs already (`test/laws/support/command_picker_laws.ex`): no merge without the
caller's permission; at most three Commands and no two of one kind; a move carries the column of its Stage. The laws
below add to them. Each law of `pick/2` takes `requires:` as the three do: a Stage of the four, a `fix` atom, a
fingerprint, a column and a head of nil or a binary, and failed commits as a list of binaries.

**Law 2.2.1. Every picked Command is well-formed.** For any Event of any kind, each Command that `pick/2`, `report/1`,
`post/1`, `redraw/1`, `stop/1` or `show/1` gives has a `command` in `CommandNames.all/0`, a `card` binary and a
`fingerprint` binary that starts with the `card` (or with `roadmap` for the redraw).
- Where: `command_picker.ex:88-184`.
- Check: property test. Why: six functions and five Event kinds; `redraw/1` calls the Roadmap, which uses `Enum`, so one
  property covers them all where a Lynx proof cannot.

**Law 2.2.2. Only a Card in Build gets the start of its Engineer, and every Card in Build gets it.** For any Event,
`pick/2` gives one `:start_engineer` if and only if `stage == :build`, with the fingerprint `<card>:start_engineer`.
- Where: `command_picker.ex:189-192`.
- Check: Lynx proof. Why: the start of an Engineer acts outside Conductor, the code is two clauses in the translated
  subset, and the proof joins the three in the same file at the cost of one theorem.

**Law 2.2.3. The merge names the head and comes only from a Card in Review.** For any Event with `merge?: true`,
`pick/2` gives `:merge_pull_request` if and only if `stage == :review`, `fix == :merge_pull_request` and the
fingerprint is a binary; the Command's `head` is the Event's `head` and its fingerprint the Event's.
- Where: `command_picker.ex:196-207`.
- Check: Lynx proof. Why: the merge is the one Command that cannot be undone; the existing law covers `merge?: false`
  only, and the `true` side is one more clause of the same translated function.

**Law 2.2.4. The code review runs only on a Card in Review, once for each commit.** For any Event, `pick/2` gives
`:review_code` if and only if `stage == :review`, `fix == :review_code` and the fingerprint is a binary; then `head`
and `fingerprint` of the Command are both that fingerprint.
- Where: `command_picker.ex:210-215`.
- Check: Lynx proof. Why: the review spends a model call outside Conductor; one clause in the subset.

**Law 2.2.5. At most one Fresh Start, and its fingerprint names its cause.** For any Event, `pick/2` gives at most one
`:fresh_start`. With `stage == :build`, `fix == :fresh_start` and a binary fingerprint `c`, it is the review's, with
fingerprint `<card>:review-failed:<c>` and `review: c`. Else with `stage == :build` and two or more failed commits, it
is the red CI's, with fingerprint `<card>:fresh-start:<newest failed commit>`. Else there is none.
- Where: `command_picker.ex:218-230,248-263`.
- Check: Lynx proof. Why: a Fresh Start clears an Engineer's session (ADR 0015), the clauses are in the subset, and the
  existing "no two of one kind" law proves the "at most one" half already, so the proof is the "which one" half.
- Candidate bug (type-level): `List.last(failed)` is nil when the newest failed commit is nil, and `<>` raises. See
  Law 3.1.3 for the input; the GitHost Sensor gives no nil head today (`sensors/git_host.ex:101`).

**Law 2.2.6. TellEngineer and the Fresh Start of red CI never come together.** For any Event, `pick/2` gives
`:tell_engineer` only when the fix is `:tell_engineer`, the fingerprint is a binary and fewer than two commits failed;
so no Event gives both `:tell_engineer` and a `:fresh_start` of red CI.
- Where: `command_picker.ex:233-243,248-254`.
- Check: Lynx proof. Why: card-lifecycle.md "Red CI" rule 5 says it in words; the two guards are in the subset, and a
  proof keeps the two numbers (`< 2`, `[_, _ | _]`) from drifting apart.

**Law 2.2.7. A move goes forward only, to the column of the Stage, and never from or to a column of no Stage.** For any
Event, `pick/2` gives `:move_card` if and only if the Stage's rank is above the column's rank in `@columns`; the
Command carries `column_of(stage)` and the fingerprint `<card>:<stage>`.
- Where: `command_picker.ex:265-302`.
- Check: unit test over the whole input. Why: four Stages and six columns (the four, nil and one other string) make 24
  inputs; the existing Lynx law proves the carried column, and `command_picker_test.exs:55,117` list part of the 24.

**Law 2.2.8. `show/1` gives one Command, keyed by the Stop and the change.** For any `StopChanged` Event, `show/1` gives
one Command: `:report_delay` with the Event's comment for `:delayed`, else `:show_state` with the Event's label and
`ended: change == :ended`; the three fingerprints `<card>:delay:<stop>`, `<card>:now:<stop>` and `<card>:now-end:<stop>`
differ for one Stop.
- Where: `command_picker.ex:170-187`.
- Check: unit test over the whole input. Why: three changes, one Command each.

**Law 2.2.9. `stop/1` ends the Engineer only when it runs.** For any `WorkEnded` Event, `stop/1` gives one
`:stop_engineer` with the fingerprint `<card>:stop_engineer` when `engineer?` is true, and none when false.
- Where: `command_picker.ex:149-152`.
- Check: unit test over the whole input. Why: one boolean; `command_picker_test.exs:267` has it.

**Law 2.2.10. `redraw/1` gives a Command if and only if the drawn text differs.** For any `Dependencies` Fact,
`redraw/1` gives one `:redraw_roadmap` whose `text` is the rendered graph, unless `drawn` equals that text, when it
gives none; two Facts with the same cards and commit give the same fingerprint.
- Where: `command_picker.ex:132-140`, `roadmap.ex:61-66`.
- Check: property test. Why: it rests on the Roadmap's `render/1`, which uses `Enum`; the generator reuses the one of
  Law 7.1.1.

---

## 3. The Facts

### 3.1 `Conductor.Core.Facts` and `Conductor.Core.Facts.FailedCommits` (`lib/conductor/core/facts.ex`, `facts/failed_commits.ex`)

**Law 3.1.1. `put/2` changes its own key, the failed commits and the approval, and nothing else.** For any Facts and any
Fact, `put(facts, fact)` equals `facts` on every key but the Fact's own kind, `:failed_commits` and `:approved`.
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
  `CommandPicker.pick/2` of a Build Event with those failed commits raises `ArgumentError` at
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

`CardChanged`, `DependenciesChanged`, `InputChanged`, `StopChanged` and `WorkEnded` (`lib/conductor/core/events/*.ex`)
hold a struct and a type each. They have no law of their own; sections 2 and 4.1 hold the laws that make and read them.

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

**Law 5.2.1. `approve/1` is idempotent and changes only `:approved`.** For any Facts,
`approve(approve(facts)) == approve(facts)`, and `approve(facts)` equals `facts` on every key but `:approved`.
- Where: `approval.ex:44-52`.
- Check: property test. Why: four clauses on a map; `Facts.put/2` calls it after every Fact, so the law must hold for
  any Facts shape, which a generator gives and four unit tests do not.

**Law 5.2.2. The approval is the Card as it stood at the move, and it stays while the column stays past Draft.** For any
Facts: after `approve/1`, `:approved` is present if and only if the column is `Build`, `Review` or `Done` and either
`:approved` was present or `:card` is present; when `:approved` was present and the column stays past Draft, it is
unchanged, whatever the new `:card`; a column of Draft, nil or another string removes it.
- Where: `approval.ex:25,44-52`.
- Check: property test. Why: the approval is the Owner's first approval; a sequence of generated Column and Card Facts
  through `Facts.put/2` tries each order (`approval_test.exs:42-75` lists four).

**Law 5.2.3. `changes/1` is empty before the move and when nothing changed, and names each change once by a stable
key.** For any Facts without `:approved`, `changes(facts) == []`. For any Facts with `:approved == :card` and a pull
request that changes no locked file the Card did not name, `changes(facts) == []`. For any Facts, the keys of
`changes(facts)` are distinct, each `input` is `:story`, `:label` or `:locked_file`, and each `text` holds the
marker `<!-- approved-input-changed input=<input> -->`.
- Where: `approval.ex:60-65,136-144`.
- Check: property test. Why: the keys are what `Events.inputs_changed/3` compares, so a repeat key would comment twice
  and a changing key would comment on every pass.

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

