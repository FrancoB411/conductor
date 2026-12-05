defmodule Conductor.Runtime.StateKeeper.EngineerMarks do
  @moduledoc """
  The helper of the StateKeeper that marks, from each `Engineers` Fact, whether the Engineer of each Card it keeps
  runs, and the time of the Engineer's last state line, in memory only. It gives the Events of the marks for the
  StateKeeper to publish:

  - a `WorkEnded` Event for a Card whose work ended and whose Engineer runs where none ran (conductor#58);
  - an `EngineerEnded` Event for a Card whose work goes on and whose Engineer ran and runs no more (conductor#202).

  It marks each Card that gives an Event, as its Events may have given it jobs (conductor#196).
  """

  alias Conductor.Core.Events
  alias Conductor.Core.Events.EngineerEnded

  @doc "The Cards with their new marks from `fact`, and the Events of the marks."
  @spec mark(%{String.t() => map()}, %{engineers: [map()]}) ::
          {%{String.t() => map()}, [struct()]}
  def mark(cards, %{engineers: engineers}) do
    running = Map.new(engineers, &{&1.card, &1.at})

    {marked, events} =
      Enum.map_reduce(cards, [], fn {card, entry}, events ->
        now = Map.has_key?(running, card)
        new = events(card, entry, now)

        {{card,
          %{entry | engineer?: now, line_at: running[card], jobs?: entry.jobs? or new != []}},
         events ++ new}
      end)

    {Map.new(marked), events}
  end

  defp events(card, %{facts: facts, walk: walk, engineer?: was, line_at: line_at}, now),
    do:
      Events.of_engineer(card, facts, walk, was, now) ++
        EngineerEnded.of(card, {was, line_at}, now, Events.ended?(facts, walk))
end
