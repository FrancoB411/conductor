defmodule Conductor.Core.Work do
  @moduledoc """
  The one rule that says when the work of a Card is over (conductor#464). `Conductor.Core.Stops` (Rule 1,
  `session-not-ended`) and `Conductor.Core.Events` (`WorkEnded`) both read it, and neither keeps its own copy. So a
  Card that the StateKeeper holds and whose Stops give `session-not-ended` is a Card whose Engineer the next Poller
  pass stops: the law of `test/conductor/runtime/work_over_law_test.exs` holds it.

  The work of a Card is over by one of four routes, in this order:

  1. `:not_open`: the StateKeeper holds no Facts of the Card, as after a start: it keeps no copy of them
     (conductor#545). No Engineer ends by it, and no Stop: the Board Sensor first reads the
     Card of a running Engineer (conductor#541) or of an open Stop (conductor#542) from Gitea, and its Facts decide.
     The Stops read the route as an unknown Card (`Conductor.Core.Stops.Known.cause/2`). A Card whose Facts hold no
     column is not open either, unless its walk gives Done (conductor#649): the Board Sensor sends the `Column` Fact
     last, after the GitHost Sensor's read of the Card, so until it comes no Sensor read the whole Card since the
     start. An unknown column is not `:off_board`.
  2. `:done`: the walk of the Card gives Done, or the Card is in the Done column with no merge: the Owner moved it
     there by hand, so the walk does not reach Done (Dendral-Platform#805).
  3. `:off_board`: the Board Sensor read no column for the Card: the Owner took it off the Board.
  4. `:closed`: the issue of the Card is closed, in any column, such as a Card that the TechLead closed in Build.

  The function is pure: the StateKeeper gives it the Facts and the walk that it holds.
  """

  alias Conductor.Core.Facts

  @typedoc "Why the work of a Card is over."
  @type why :: :not_open | :done | :off_board | :closed

  @doc """
  Why the work of a Card with `facts` and `walk` is over, or nil while it goes on. `facts` is nil for a Card that the
  StateKeeper holds no Facts of.

      iex> Conductor.Core.Work.over(nil, nil)
      :not_open
      iex> Conductor.Core.Work.over(%{blockers: []}, %{stage: :draft})
      :not_open
      iex> Conductor.Core.Work.over(%{column: "Done"}, %{stage: :done})
      :done
      iex> Conductor.Core.Work.over(%{column: "Done"}, %{stage: :review})
      :done
      iex> Conductor.Core.Work.over(%{column: nil}, %{stage: :build})
      :off_board
      iex> Conductor.Core.Work.over(%{column: "Build", card: %Conductor.Core.Facts.Card{card: "c#1", state: "closed"}}, %{stage: :build})
      :closed
      iex> Conductor.Core.Work.over(%{column: "Build"}, %{stage: :build})
      nil
  """
  @spec over(Facts.t() | nil, map() | nil) :: why() | nil
  def over(nil, _walk), do: :not_open
  def over(_facts, %{stage: :done}), do: :done
  def over(facts, _walk) when not is_map_key(facts, :column), do: :not_open
  def over(%{column: "Done"}, _walk), do: :done
  def over(%{column: nil}, _walk), do: :off_board
  def over(%{card: %{state: "closed"}}, _walk), do: :closed
  def over(_facts, _walk), do: nil

  @doc "True when the work of a Card with `facts` and `walk` is over (`over/2`)."
  @spec over?(Facts.t() | nil, map() | nil) :: boolean()
  def over?(facts, walk), do: over(facts, walk) != nil
end
