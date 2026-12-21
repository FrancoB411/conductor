defmodule Conductor.Core.Events.MovedBack do
  @moduledoc """
  The Event the StateKeeper publishes when a Check that failed moves a Card back to an earlier Stage (conductor#59),
  such as a branch behind master that moves a Card from Review back to Build. It holds the Card, the Stage it left
  (`from`), the Stage it shows now (`to`), the newest commit of its pull request (nil before it has one), and the Reason
  of the move back (`Conductor.Core.Reasons.moved_back/2`). The CommandPicker picks one comment on the Card from it
  (`Conductor.Core.CommandPicker.back/1`), so the Owner reads the Reason on the Card. The Board column stays where it
  is: the Board moves forward only (guides/architecture/card-lifecycle.md, "Board sync").

  `of/4` makes it. Two drops are no failure, so they give none: the Owner's own move out of Build (`MovedIntoBuild`),
  and a new commit of a Card in Review, which only waits for CI (`CIEnded`, and `CommitMatches` and
  `RequiredChecksReported`, which wait on the reports of CI on the newest commit and have no fix). The GitHost Sensor
  sends the required checks of a new commit just before its pull request, so for one walk they name a newer commit than
  the head; that walk gives no comment either (conductor#408). A restart gives none: the walk before it is unknown.

  A stop at a Check that gives Wait is no failure either (conductor#630): the code review runs in Build, so a green new
  commit of a Card in Review waits in Build for its review (`CodeReviewPassed`) or for the search for shortcut tags
  (`NoShortcuts`). A review whose budget is spent gives Fail, so its stop still gives the Event.
  """

  alias Conductor.Core.Facts
  alias Conductor.Core.Lifecycle.Checks.CIEnded
  alias Conductor.Core.Lifecycle.Checks.CommitMatches
  alias Conductor.Core.Lifecycle.Checks.MovedIntoBuild
  alias Conductor.Core.Lifecycle.Checks.RequiredChecksReported
  alias Conductor.Core.Reasons

  @type t :: %__MODULE__{
          card: String.t(),
          from: atom(),
          to: atom(),
          head: String.t() | nil,
          reason: String.t()
        }

  @enforce_keys [:card, :from, :to, :reason]
  defstruct [:card, :from, :to, :head, :reason]

  # The Checks whose fail is no failure: the Owner's move, and the waits on CI of a new commit.
  @no_failure [MovedIntoBuild, CIEnded, CommitMatches, RequiredChecksReported]

  # The place of each Stage in the order of the Stages.
  @ranks %{draft: 0, build: 1, review: 2, done: 3}

  @doc """
  The Event of `card` when its walk goes from `before` to `walk` with `facts`: one `MovedBack` when the Stage drops
  because a Check failed, none otherwise.
  """
  @spec of(String.t(), map(), map() | nil, map()) :: [t()]
  def of(_card, _facts, nil, _walk), do: []

  def of(card, facts, %{stage: from}, %{stage: to, check: check} = walk)
      when check not in @no_failure do
    if @ranks[to] < @ranks[from] and check.check(facts) != :wait,
      do: [
        %__MODULE__{
          card: card,
          from: from,
          to: to,
          head: Facts.head(facts),
          reason: Reasons.moved_back(walk, facts)
        }
      ],
      else: []
  end

  def of(_card, _facts, _before, _walk), do: []
end
