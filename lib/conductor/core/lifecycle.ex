defmodule Conductor.Core.Lifecycle do
  @moduledoc """
  Walks the three Transitions of a Card in order (guides/architecture/card-lifecycle.md, section 2). The Card's Stage
  is the Stage before the first Transition whose Check does not pass, and `done` when all three pass. The CheckStep
  that stops the walk names its fix Command (section 4).

  The StateKeeper calls `walk/1`; a pure function, so the same Facts always give the same result.
  """

  alias Conductor.Core.Lifecycle.Transitions.BuildToReview
  alias Conductor.Core.Lifecycle.Transitions.DraftToBuild
  alias Conductor.Core.Lifecycle.Transitions.ReviewToDone

  @typedoc "The four Stages of a Card."
  @type stage :: :draft | :build | :review | :done

  @typedoc "The Facts of one Card that the CheckSteps read."
  @type facts :: %{
          optional(:column) => String.t(),
          optional(:pull_request) => Conductor.Core.Facts.PullRequest.t()
        }

  @typedoc "The result of a walk: the Stage, the fix Command of the CheckStep that stops it, and that fix's fingerprint."
  @type result :: %{stage: stage(), fix: atom() | nil, fingerprint: String.t() | nil}

  @transitions [DraftToBuild, BuildToReview, ReviewToDone]

  @doc "The Stage of the Card with `facts`, and the fix Command of the first CheckStep that does not pass."
  @spec walk(facts()) :: result()
  def walk(facts) do
    Enum.find_value(
      @transitions,
      %{stage: :done, fix: nil, fingerprint: nil},
      &stopped_at(&1, facts)
    )
  end

  defp stopped_at(transition, facts) do
    case Enum.find(transition.check_steps(), &(&1.check(facts) == :fail)) do
      nil ->
        nil

      step ->
        %{stage: transition.from(), fix: step.fix(), fingerprint: fingerprint(step.fix(), facts)}
    end
  end

  # shortcut: the fingerprint of the merge is the pull request's newest commit, the Fingerprinter card hashes the Facts
  # each CheckStep reads
  defp fingerprint(nil, _facts), do: nil
  defp fingerprint(_fix, %{pull_request: %{head: head}}), do: head
  defp fingerprint(_fix, _facts), do: nil
end
