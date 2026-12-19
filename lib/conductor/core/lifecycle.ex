defmodule Conductor.Core.Lifecycle do
  @moduledoc """
  Walks the three Transitions of a Card in order (guides/architecture/card-lifecycle.md, section 2). The Card's Stage
  is the Stage before the first Transition with a Check that does not pass, and `done` when all three pass. A Check that
  gives Wait stops the walk as one that gives Fail (conductor#470). The Check that stops the walk names its fix Command
  (section 4).

  A merged pull request ends the walk once `DraftToBuild` passes: the Card is `done`, with no fix, whoever merged it,
  whatever its CI result, in Build, Review or Done (conductor#171; docs/decisions/20261204203015-a-merge-ends-the-card.md).
  The Owner's move into Build and the merge are the Owner's two approvals, so no Check that gates the Card runs after
  the merge. A Card in Draft stays the Owner's. The walk of a merged Card then runs one Check, `Shipped`, and keeps its
  result with the others, but the result never changes the Stage: in this Expand step `Shipped` only warns
  (conductor#514; docs/decisions/20261218020136-shipped-only-warns.md). So the work of a merged Card ends at the merge,
  and its Engineer with it.

  The walk runs the Checks of each Transition that only read Facts before those that wait on outside work, and keeps
  the order inside each group (`Conductor.Core.Lifecycle.CheckTemplate`).

  A request to run a Check again (the Card's `:run_again` Fact, conductor#204) drops the saved result of that Check:
  its time joins the Check's fingerprint, so the walk runs the Check again. When that Check stops the walk, the result
  names the time (`again`), and the EventBus keys the fix Command with it, so ObanUniqueJob runs the fix once
  more. `checks/0` lists every Check, so `Conductor.Core.Facts.RunAgain` finds a Check by its name. A failed review
  with fix tries left is CodeReviewPassed's result in Build: a request to run CodeReviewPassed again sets it aside until
  a review answers the request, so the review runs again on the same commit (conductor#473).

  The StateKeeper calls `walk/3`; a pure function, so the same Card, Facts and saved results always give the same
  result. After each walk it calls `ran/2`, the Checks the walk ran, whose results Conductor posts on the Card's pull
  request (conductor#54).
  """

  alias Conductor.Core.Fingerprinter
  alias Conductor.Core.Lifecycle.CheckTemplate
  alias Conductor.Core.Lifecycle.ReviewAgain
  alias Conductor.Core.Lifecycle.Transitions.BuildToReview
  alias Conductor.Core.Lifecycle.Transitions.DraftToBuild
  alias Conductor.Core.Lifecycle.Transitions.ReviewToDone

  @typedoc "The four Stages of a Card."
  @type stage :: :draft | :build | :review | :done

  @typedoc "The Facts of one Card that the Checks read."
  @type facts :: Conductor.Core.Facts.t()

  @typedoc """
  The result of a walk: the Stage, the fix Command of the Check that stops it, and that fix's fingerprint. `check`
  names the module of the Check that stops the walk, so the Reason of a move back names it (conductor#59); a walk to
  Done has none. When the Owner or the TechLead asked to run that Check again, `again` names the time of the newest
  request (conductor#204).
  """
  @type result :: %{
          required(:stage) => stage(),
          required(:fix) => atom() | nil,
          required(:fingerprint) => String.t() | nil,
          optional(:check) => module(),
          optional(:again) => String.t()
        }

  @typedoc "The saved result of each Check, by module, with the fingerprint of the Facts it read."
  @type results :: %{module() => %{fingerprint: String.t(), result: CheckTemplate.result()}}

  @transitions [DraftToBuild, BuildToReview, ReviewToDone]

  @doc "Each Check of the three Transitions, once, in the order of the Transitions."
  @spec checks() :: [module()]
  def checks,
    do: Enum.uniq(for transition <- @transitions, check <- transition.checks(), do: check)

  @doc """
  The Stage of `card` with `facts`, the fix Command of the first Check that does not pass, and the saved results.

  For each Check it walks, it reuses the result in `saved` while the fingerprint of the Facts the Check reads
  stays the same, and runs the Check again when it changes (conductor#71). The results it gives hold `saved` with
  the result of each Check it walked, so they hold at most one result for each Check.

  A merged pull request gives `done` with no fix once `DraftToBuild` passes. The walk then runs only `Shipped`, whose
  result the results hold and the Stage does not read (conductor#514).

  No fingerprint names the Card since conductor#103, so the walk does not read `card`; the callers name it still.
  """
  @spec walk(String.t(), facts(), results()) :: {result(), results()}
  def walk(_card, facts, saved) do
    merged? = match?(%{pull_request: %{merged: true}}, facts)

    Enum.reduce_while(@transitions, {%{stage: :done, fix: nil, fingerprint: nil}, saved}, fn
      transition, walked when merged? and transition != DraftToBuild ->
        {:halt, after_merge(facts, walked)}

      transition, {done, results} ->
        case first_fail(transition.checks(), facts, results) do
          {nil, results} ->
            {:cont, {done, results}}

          {{check, fingerprint}, results} ->
            {:halt, {stop(transition, check, facts, fingerprint), results}}
        end
    end)
  end

  @doc """
  The result of `Shipped` for a merged pull request in `facts`, from `results`, the results of its walk; nil before the
  merge, and before the walk ran it (conductor#514). The `card` query shows it.
  """
  @spec shipped(facts(), results()) :: CheckTemplate.result() | nil
  def shipped(%{pull_request: %{merged: true}}, results),
    do: get_in(results, [ReviewToDone.after_merge(), :result])

  def shipped(_facts, _results), do: nil

  # The walk of a merged Card once `DraftToBuild` passes: `done`, with the result of `Shipped`, the one Check that it
  # runs after the merge (conductor#514). Its result never stops the walk: the Card is `done` whatever it gives.
  defp after_merge(facts, {done, results}) do
    {_fail, results} = first_fail([ReviewToDone.after_merge()], facts, results)
    {done, results}
  end

  @doc """
  The Checks that the walk of `facts` ran after `DraftToBuild`, in the order it ran them, each with its result in
  `results`, the results that `walk/3` gave for the same Facts. The walk stops at the first Check that does not pass,
  so the list ends there. It is empty when a Check of `DraftToBuild` does not pass. When the pull request is merged it
  holds only `Shipped`, the one Check that the walk runs after the merge, once the walk ran it (conductor#514). The
  Checks of `DraftToBuild` have no commit, so the list leaves them out (conductor#54). A Check of two Transitions, such
  as `CIGreen`, is in the list once.
  """
  @spec ran(facts(), results()) :: [{module(), CheckTemplate.result()}]
  def ran(%{pull_request: %{merged: true}} = facts, results) do
    case shipped(facts, results) do
      nil -> []
      result -> [{ReviewToDone.after_merge(), result}]
    end
  end

  def ran(_facts, results) do
    @transitions
    |> Enum.reduce_while([], fn transition, ran ->
      case results_until_fail(transition, results) do
        {:pass, checks} -> {:cont, ran ++ checks}
        {:fail, checks} -> {:halt, ran ++ checks}
      end
    end)
    |> Enum.reject(fn {check, _result} -> check in DraftToBuild.checks() end)
    |> Enum.uniq_by(fn {check, _result} -> check end)
  end

  # The saved result of each Check of `transition`, in the walk's order, up to the first that does not pass.
  defp results_until_fail(transition, results) do
    Enum.reduce_while(CheckTemplate.order(transition.checks()), {:pass, []}, fn check,
                                                                                {:pass, ran} ->
      result = get_in(results, [check, :result])
      ran = ran ++ [{check, result}]
      if result == :pass, do: {:cont, {:pass, ran}}, else: {:halt, {:fail, ran}}
    end)
  end

  # The first of `checks` that does not pass, in the walk's order, with its fingerprint (nil when all pass), and the
  # results with each Check it ran or reused. The saved result's fingerprint holds the time of the newest request to
  # run the Check again, so a new request drops the saved result.
  defp first_fail(checks, facts, results) do
    Enum.reduce_while(CheckTemplate.order(checks), {nil, results}, fn check, {nil, results} ->
      fingerprint = Fingerprinter.fingerprint(check, facts)
      saved_as = saved_as(fingerprint, again(check, facts))

      result =
        case results do
          %{^check => %{fingerprint: ^saved_as, result: saved}} -> saved
          _changed -> check.check(facts)
        end

      results = Map.put(results, check, %{fingerprint: saved_as, result: result})

      if result == :pass,
        do: {:cont, {nil, results}},
        else: {:halt, {{check, fingerprint}, results}}
    end)
  end

  # The result of a walk that `check` of `transition` stops: its fix, the fingerprint of the fix, the Check, and the
  # time of the newest request to run `check` again, when one exists. A request to run CodeReviewPassed again sets a
  # failed review aside, so a stop at ReviewNotFailed runs the review (`ReviewAgain.stop/2`, conductor#473).
  defp stop(transition, check, facts, fingerprint) do
    {check, at} = ReviewAgain.stop(check, facts)
    fix = check.fix()

    stop = %{
      stage: transition.from(),
      fix: fix,
      fingerprint: fix_fingerprint(check, fix, facts, {fingerprint, at}),
      check: check
    }

    if at, do: Map.put(stop, :again, at), else: stop
  end

  # A request at `at` to run CodeReviewPassed, the one Check whose fix is the code review, again keeps the newest commit
  # as the fingerprint of the review, even when a review of that commit exists (conductor#322): CheckRanAgain keys the
  # review with the time of the request, so ObanUniqueJob runs it once more, and drops the plain one.
  defp fix_fingerprint(_check, :review_code, %{pull_request: %{head: head}}, {_fingerprint, at})
       when is_binary(at),
       do: head

  # A stop at a Check whose fix the merge queue gives, MasterCurrent, with no request to run it again gives no
  # fingerprint, so the Card's own Event updates no branch: the merge queue of the Build queue pass updates only the
  # next green branch of each repo (conductor#548, `Conductor.Core.CommandPicker.admit/1`). A request to run
  # MasterCurrent again still updates at once, and NoConflicts keeps its fingerprint: its update only tells the
  # Engineer of a conflict.
  defp fix_fingerprint(check, fix, facts, {fingerprint, at}) do
    if at == nil and CheckTemplate.queued?(check),
      do: nil,
      else: fingerprint(fix, facts, fingerprint)
  end

  # The time of the newest request to run `check` again that no review answered, or nil.
  defp again(check, facts), do: ReviewAgain.again(check, facts)

  defp saved_as(fingerprint, nil), do: fingerprint
  defp saved_as(fingerprint, at), do: Fingerprinter.again(fingerprint, at)

  # TellEngineer tells the Engineer once for each red commit, so its fingerprint is the newest commit, which
  # TellEngineer names (conductor#66). ObanUniqueJob runs every other fix Command once for each fingerprint of the Facts
  # that its Check reads. No Check starts the Engineer: the CommandPicker starts it from the Stage
  # (conductor#103).
  defp fingerprint(nil, _facts, _fingerprint), do: nil

  defp fingerprint(:tell_engineer, facts, _fingerprint),
    do: head(facts)

  # The update of a branch behind master runs once for each newest commit (conductor#49): an update gives a new commit,
  # and a conflict goes to the Engineer once for that commit, however often master moves before its push.
  defp fingerprint(:update_branch, facts, _fingerprint),
    do: head(facts)

  # The code review runs once for each commit (conductor#165): its fingerprint is the newest commit while no review of
  # that commit exists, and nil after, so the CommandPicker never picks a second review of one commit. A request to run
  # CodeReviewPassed again keeps the newest commit (`fix_fingerprint/4`). The Fresh Start of a failed review names the
  # reviewed commit, so the Engineer gets one for each failed review.
  defp fingerprint(
         :review_code,
         %{code_review: %{commit: head}, pull_request: %{head: head}},
         _fp
       ),
       do: nil

  defp fingerprint(:review_code, facts, _fingerprint),
    do: head(facts)

  # The search for the shortcut tags that the Card fixes runs once for each commit and list (conductor#198): its
  # fingerprint is the newest commit and the listed tags while no search of both exists, and nil after, so the
  # CommandPicker never picks a second search of one commit and list. The walk reaches ReviewToDone only with a commit.
  defp fingerprint(
         :find_shortcuts,
         %{
           shortcuts: %{listed: listed, search: %{commit: head, listed: listed}},
           pull_request: %{head: head}
         },
         _fp
       ),
       do: nil

  defp fingerprint(
         :find_shortcuts,
         %{shortcuts: %{listed: listed}, pull_request: %{head: head}},
         _fp
       ),
       do: head <> ":" <> Enum.join(listed, ",")

  # The notice of a stale Epic test goes once for each Feature and Epic test (conductor#201): its fingerprint hashes the
  # Scenarios of both, so a push that leaves the Epic test as it was tells the Engineer nothing again. While the Epic
  # test is of an older commit than the newest, it is nil: the Sensor reads the newest commit at its next pass.
  defp fingerprint(
         :notify_engineer,
         %{
           epic: %{scenarios: scenarios, test: %{commit: head} = test},
           pull_request: %{head: head}
         },
         _fp
       ),
       do: Fingerprinter.hash([scenarios, test.scenarios])

  defp fingerprint(:notify_engineer, _facts, _fingerprint), do: nil

  defp fingerprint(:fresh_start, facts, _fingerprint),
    do: reviewed(facts)

  defp fingerprint(_fix, _facts, fingerprint), do: fingerprint

  # The newest commit of the pull request, and the commit of the newest code review; nil before each exists.
  defp head(facts), do: facts[:pull_request] && facts.pull_request.head

  defp reviewed(facts), do: facts[:code_review] && facts.code_review.commit
end
