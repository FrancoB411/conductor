defmodule Conductor.Core.Lifecycle do
  @moduledoc """
  Walks the three Transitions of a Card in order (guides/architecture/card-lifecycle.md, section 2). The Card's Stage
  is the Stage before the first Transition whose Check does not pass, and `done` when all three pass. The CheckStep
  that stops the walk names its fix Command (section 4).

  A merged pull request ends the walk once `DraftToBuild` passes: the Card is `done`, with no fix, whoever merged it,
  whatever its CI result, in Build, Review or Done (conductor#171; docs/decisions/20261204203015-a-merge-ends-the-card.md).
  The Owner's move into Build and the merge are the Owner's two approvals, so no CheckStep runs after the merge. A
  Card in Draft stays the Owner's.

  The StateKeeper calls `walk/3`; a pure function, so the same Card, Facts and saved results always give the same
  result.
  """

  alias Conductor.Core.Fingerprinter
  alias Conductor.Core.Lifecycle.Transitions.BuildToReview
  alias Conductor.Core.Lifecycle.Transitions.DraftToBuild
  alias Conductor.Core.Lifecycle.Transitions.ReviewToDone

  @typedoc "The four Stages of a Card."
  @type stage :: :draft | :build | :review | :done

  @typedoc "The Facts of one Card that the CheckSteps read."
  @type facts :: Conductor.Core.Facts.t()

  @typedoc "The result of a walk: the Stage, the fix Command of the CheckStep that stops it, and that fix's fingerprint."
  @type result :: %{stage: stage(), fix: atom() | nil, fingerprint: String.t() | nil}

  @typedoc "The saved result of each CheckStep, by module, with the fingerprint of the Facts it read."
  @type results :: %{module() => %{fingerprint: String.t(), result: :pass | :fail}}

  @transitions [DraftToBuild, BuildToReview, ReviewToDone]

  @doc """
  The Stage of `card` with `facts`, the fix Command of the first CheckStep that does not pass, and the saved results.

  For each CheckStep it walks, it reuses the result in `saved` while the fingerprint of the Facts the CheckStep reads
  stays the same, and runs the CheckStep again when it changes (conductor#71). The results it gives hold `saved` with
  the result of each CheckStep it walked, so they hold at most one result for each CheckStep.

  A merged pull request gives `done` with no fix once `DraftToBuild` passes, and runs no later CheckStep.

  No fingerprint names the Card since conductor#103, so the walk does not read `card`; the callers name it still.
  """
  @spec walk(String.t(), facts(), results()) :: {result(), results()}
  def walk(_card, facts, saved) do
    merged? = match?(%{pull_request: %{merged: true}}, facts)

    Enum.reduce_while(@transitions, {%{stage: :done, fix: nil, fingerprint: nil}, saved}, fn
      transition, {done, results} when merged? and transition != DraftToBuild ->
        {:halt, {done, results}}

      transition, {done, results} ->
        case first_fail(transition.check_steps(), facts, results) do
          {nil, results} ->
            {:cont, {done, results}}

          {{step, fingerprint}, results} ->
            fix = step.fix()

            stop = %{
              stage: transition.from(),
              fix: fix,
              fingerprint: fingerprint(fix, facts, fingerprint)
            }

            {:halt, {stop, results}}
        end
    end)
  end

  # The first of `steps` that does not pass, with its fingerprint (nil when all pass), and the results with each step
  # it ran or reused.
  defp first_fail(steps, facts, results) do
    Enum.reduce_while(steps, {nil, results}, fn step, {nil, results} ->
      fingerprint = Fingerprinter.fingerprint(step, facts)

      result =
        case results do
          %{^step => %{fingerprint: ^fingerprint, result: saved}} -> saved
          _changed -> step.check(facts)
        end

      results = Map.put(results, step, %{fingerprint: fingerprint, result: result})

      if result == :pass,
        do: {:cont, {nil, results}},
        else: {:halt, {{step, fingerprint}, results}}
    end)
  end

  # TellEngineer tells the Engineer once for each red commit, so its fingerprint is the newest commit, which
  # TellEngineer names (conductor#66). ObanUniqueJob runs every other fix Command once for each fingerprint of the Facts
  # that its CheckStep reads. No CheckStep starts the Engineer: the CommandPicker starts it from the Stage
  # (conductor#103).
  defp fingerprint(nil, _facts, _fingerprint), do: nil

  defp fingerprint(:tell_engineer, facts, _fingerprint),
    do: get_in(facts, [:pull_request, Access.key(:head)])

  # The code review runs once for each commit (conductor#165): its fingerprint is the newest commit while no review of
  # that commit exists, and nil after, so the CommandPicker never picks a second review of one commit. The Fresh Start
  # of a failed review names the reviewed commit, so the Engineer gets one for each failed review.
  defp fingerprint(
         :review_code,
         %{code_review: %{commit: head}, pull_request: %{head: head}},
         _fp
       ),
       do: nil

  defp fingerprint(:review_code, facts, _fingerprint),
    do: get_in(facts, [:pull_request, Access.key(:head)])

  defp fingerprint(:fresh_start, facts, _fingerprint),
    do: get_in(facts, [:code_review, Access.key(:commit)])

  defp fingerprint(_fix, _facts, fingerprint), do: fingerprint
end
