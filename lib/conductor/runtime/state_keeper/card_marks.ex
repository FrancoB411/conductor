defmodule Conductor.Runtime.StateKeeper.CardMarks do
  @moduledoc """
  The helper of the StateKeeper that keeps the marks of each Card it keeps, in memory only: whether the Card's
  Engineer runs, the time of the Engineer's last state line, and whether the Card's Events may have given it jobs.

  From each `Engineers` Fact it marks whether the Engineer of each Card runs, and gives the Events of the marks for the
  StateKeeper to publish:

  - a `WorkEnded` Event for each Card whose work is over (`Conductor.Core.Work.over/2`) and whose Engineer runs, at
    each Fact (conductor#58, conductor#464). It is a level, not a change, so an end that Conductor missed still stops
    the Engineer at the next Poller pass. A running Engineer of a Card that the StateKeeper does not hold gets it too:
    that Card is not open;
  - an `EngineerEnded` Event for a Card whose work goes on and whose Engineer ran and runs no more (conductor#202).

  It also marks whether the TechLead's session runs, and gives a `TechLeadMissing` Event when a Fact first finds it
  missing (conductor#291).

  It marks each Card that gives an Event, as its Events may have given it jobs, and deletes the jobs that ran of each
  marked Done Card (conductor#196).

  It also keeps the turns of the Engineers under the Engineer limit, through its helper `StateKeeper.EngineerQueue`,
  and the runtime Settings, through `StateKeeper.Settings` (conductor#203).
  """

  alias Conductor.Core.Events
  alias Conductor.Core.Events.EngineerEnded
  alias Conductor.Core.Events.TechLeadMissing
  alias Conductor.Core.Work
  alias Conductor.Runtime.StateKeeper.CardTable
  alias Conductor.Runtime.StateKeeper.EngineerQueue
  alias Conductor.Runtime.StateKeeper.Settings

  @doc "The Cards with their new Engineer marks from `fact`, and the Events of the marks."
  @spec mark_engineers(%{String.t() => map()}, %{engineers: [map()]}) ::
          {%{String.t() => map()}, [struct()]}
  def mark_engineers(cards, %{engineers: engineers}) do
    running = Map.new(engineers, &{&1.card, &1.at})

    {marked, events} =
      Enum.map_reduce(cards, [], fn {card, entry}, events ->
        now = Map.has_key?(running, card)
        new = events(card, entry, now)

        {{card,
          %{entry | engineer?: now, line_at: running[card], jobs?: entry.jobs? or new != []}},
         events ++ new}
      end)

    {Map.new(marked), events ++ not_open(cards, Map.keys(running))}
  end

  # The `WorkEnded` Event of each running Engineer of a Card that the StateKeeper does not hold (conductor#464). A
  # session whose name names no Card has no Card (nil), and gets none.
  defp not_open(cards, running) do
    for card <- Enum.sort(running),
        is_binary(card),
        not Map.has_key?(cards, card),
        event <- Events.of_running(card, nil, nil, true),
        do: event
  end

  @doc """
  The new mark of the TechLead's session from `fact`, where the last Fact gave `was`, at the Clock time `at` (Unix
  seconds, or nil before the first Clock Fact), and the `TechLeadMissing` Event when the session went missing.
  """
  @spec mark_tech_lead(
          TechLeadMissing.mark(),
          %{tech_lead: TechLeadMissing.mark()},
          integer() | nil
        ) ::
          {TechLeadMissing.mark(), [TechLeadMissing.t()]}
  def mark_tech_lead(was, %{tech_lead: now}, at), do: TechLeadMissing.of(was, now, at)

  @doc """
  The Cards with each Card of `events` that the StateKeeper keeps marked: its Events may have given it jobs. An Event of
  no Card, such as `ToDoChanged`, marks none.
  """
  @spec mark_jobs(%{String.t() => map()}, [map()]) :: %{String.t() => map()}
  def mark_jobs(cards, events) do
    Enum.reduce(events, cards, fn
      %{card: card}, cards when is_map_key(cards, card) -> put_in(cards[card].jobs?, true)
      _event, cards -> cards
    end)
  end

  @doc """
  Deletes the jobs that ran of each Done Card that published an Event since its last delete, once a Poller pass. The
  Commands that Done picks run after the step into Done, so their jobs go here. The Card stays marked while a job of
  it waits, so its jobs go when the last one ran, and a later Event marks it again (conductor#196).
  """
  @spec delete_done_jobs(%{String.t() => map()}) :: %{String.t() => map()}
  def delete_done_jobs(cards) do
    for {card, entry} <- cards, into: %{} do
      if entry.jobs? and match?(%{stage: :done}, entry.walk),
        do: {card, %{entry | jobs?: CardTable.delete_jobs(card) == :waiting}},
        else: {card, entry}
    end
  end

  defp events(card, %{facts: facts, walk: walk, engineer?: was, line_at: line_at}, now),
    do:
      Events.of_running(card, facts, walk, now) ++
        EngineerEnded.of(card, {was, line_at}, now, Work.over?(facts, walk))

  @doc "The turns of a new StateKeeper (`StateKeeper.EngineerQueue.new/0`)."
  defdelegate new_turns(), to: EngineerQueue, as: :new

  @doc "What an `Engineers` Fact sees (`StateKeeper.EngineerQueue.seen/1`)."
  defdelegate seen(engineers), to: EngineerQueue

  @doc "The Events and the new turns of one pass (`StateKeeper.EngineerQueue.pass/5`)."
  defdelegate turns(cards, order, seen, turns, now), to: EngineerQueue, as: :pass

  @doc "The Board order of the Build column after a `Column` Fact (`StateKeeper.EngineerQueue.order/3`)."
  defdelegate order(order, card, column), to: EngineerQueue

  @doc "What the Controls page shows (`StateKeeper.Settings.controls/1`)."
  defdelegate controls(queue), to: Settings

  @doc "Saves the Owner's change of the Settings (`StateKeeper.Settings.save/2`)."
  defdelegate save_settings(changes, now), to: Settings, as: :save
end
