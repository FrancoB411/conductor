defmodule Conductor.Core.Lifecycle do
  @moduledoc """
  Walks the three Transitions of a Card in order (guides/architecture/card-lifecycle.md, section 2). The Card's Stage
  is the Stage before the first Transition whose Check does not pass, and `done` when all three pass. The CheckStep
  that stops the walk names its fix Command (section 4).

  The StateKeeper calls `walk/2`; a pure function, so the same Card and Facts always give the same result.
  """

  alias Conductor.Core.Lifecycle.Transitions.BuildToReview
  alias Conductor.Core.Lifecycle.Transitions.DraftToBuild
  alias Conductor.Core.Lifecycle.Transitions.ReviewToDone

  @typedoc "The four Stages of a Card."
  @type stage :: :draft | :build | :review | :done

  @typedoc "The Facts of one Card that the CheckSteps read."
  @type facts :: %{
          optional(:column) => String.t(),
          optional(:pull_request) => Conductor.Core.Facts.PullRequest.t(),
          optional(:failed_commits) => Conductor.Core.Facts.FailedCommits.t()
        }

  @typedoc "The result of a walk: the Stage, the fix Command of the CheckStep that stops it, and that fix's fingerprint."
  @type result :: %{stage: stage(), fix: atom() | nil, fingerprint: String.t() | nil}

  @transitions [DraftToBuild, BuildToReview, ReviewToDone]

  @doc "The Stage of `card` with `facts`, and the fix Command of the first CheckStep that does not pass."
  @spec walk(String.t(), facts()) :: result()
  def walk(card, facts) do
    Enum.find_value(
      @transitions,
      %{stage: :done, fix: nil, fingerprint: nil},
      &stopped_at(&1, card, facts)
    )
  end

  defp stopped_at(transition, card, facts) do
    case Enum.find(transition.check_steps(), &(&1.check(facts) == :fail)) do
      nil ->
        nil

      step ->
        fix = step.fix()
        %{stage: transition.from(), fix: fix, fingerprint: fingerprint(fix, card, facts)}
    end
  end

  # The Engineer starts once for each Card, so the fingerprint of its start is the Card's name.
  # shortcut: the fingerprint of the merge is the pull request's newest commit, the Fingerprinter card hashes the Facts
  # each CheckStep reads
  defp fingerprint(nil, _card, _facts), do: nil
  defp fingerprint(:start_engineer, card, _facts), do: "#{card}:start_engineer"
  defp fingerprint(_fix, _card, facts), do: get_in(facts, [:pull_request, Access.key(:head)])
end
