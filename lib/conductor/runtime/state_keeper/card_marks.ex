defmodule Conductor.Runtime.StateKeeper.CardMarks do
  @moduledoc """
  The helper of the StateKeeper that keeps the marks of each Card it keeps, in memory only: whether the Card's
  Engineer runs, and whether the Card's Events may have given it jobs.

  From each `Engineers` Fact it marks whether the Engineer of each Card runs, and gives the Events of the marks for the
  StateKeeper to publish:

  - a `WorkEnded` Event for each Card whose work is over (`Conductor.Core.Work.over/2`) and whose Engineer runs, at
    each Fact (conductor#58, conductor#464). It is a level, not a change, so an end that Conductor missed still stops
    the Engineer at the next Poller pass. A running Engineer of a Card that the StateKeeper does not hold gets none: the
    Board Sensor reads that Card from Gitea first (`StateKeeper.cards_in/1`, conductor#541);
  - an `EngineerEnded` Event for each Card in Build or Review whose work goes on, with no running Engineer and no
    Command in flight, at each Fact (conductor#202, conductor#538). It is a level too, so an Engineer that ended while
    Conductor was down loses its `Building` label at the first Poller pass after the start.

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
  alias Conductor.Runtime.StateKeeper.CardTable
  alias Conductor.Runtime.StateKeeper.EngineerQueue
  alias Conductor.Runtime.StateKeeper.Settings
  alias Conductor.Runtime.StateKeeper.StopTable

  @doc """
  The Cards with their new Engineer marks from `fact`, and the Events of the marks. `acting` holds the Commands in
  flight by Card (`StateKeeper.StopTable.acting/0`), or `:error` when the read failed: then no Card gives an
  `EngineerEnded` Event this pass.
  """
  @spec mark_engineers(%{String.t() => map()}, %{engineers: [map()]}, map() | :error) ::
          {%{String.t() => map()}, [struct()]}
  def mark_engineers(cards, %{engineers: engineers}, acting) do
    running = Map.new(engineers, &{&1.card, true})

    {marked, events} =
      Enum.map_reduce(cards, [], fn {card, entry}, events ->
        now = Map.has_key?(running, card)
        new = events(card, entry, now, acting == :error or Map.has_key?(acting, card))

        {{card, %{entry | engineer?: now, jobs?: entry.jobs? or new != []}}, events ++ new}
      end)

    {Map.new(marked), events}
  end

  @doc """
  The Commands in flight by Card, for `mark_engineers/3` (`StateKeeper.StopTable.acting/0`, conductor#538), or
  `:error` when the read failed.
  """
  @spec acting() :: %{binary() => map()} | :error
  def acting, do: with({:ok, acting} <- StopTable.acting(), do: acting)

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
  Deletes the jobs that ran of each Done Card that published an Event since its last delete, once a Poller pass, with
  the `Engineers` Fact `fact`. The Commands that Done picks run after the step into Done, so their jobs go here. The
  Card stays marked while a job of it waits, so its jobs go when the last one ran, and a later Event marks it again
  (conductor#196). The jobs of a Card whose Engineer the Fact still finds stay too: the Stops read its done Stop
  Command from them, and give `session-not-ended` (conductor#545).
  """
  @spec delete_ran_jobs(%{String.t() => map()}, %{required(:engineers) => list()}) ::
          %{String.t() => map()}
  def delete_ran_jobs(cards, %{engineers: engineers}) do
    running = for %{card: card} <- engineers, do: card

    for {card, entry} <- cards, into: %{} do
      if entry.jobs? and match?(%{stage: :done}, entry.walk) and card not in running,
        do: {card, %{entry | jobs?: CardTable.delete_jobs(card) == :waiting}},
        else: {card, entry}
    end
  end

  defp events(card, %{facts: facts, walk: walk}, now, acting?),
    do:
      Events.of_running(card, facts, walk, now) ++
        EngineerEnded.of(card, {facts, walk}, now, acting?)

  @doc "The turns of a new StateKeeper (`StateKeeper.EngineerQueue.new/0`)."
  defdelegate new_turns(), to: EngineerQueue, as: :new

  @doc "What an `Engineers` Fact sees (`StateKeeper.EngineerQueue.seen/1`)."
  defdelegate seen(engineers), to: EngineerQueue

  @doc "The Events and the new turns of one pass (`StateKeeper.EngineerQueue.pass/5`)."
  defdelegate turns(cards, order, seen, turns, now), to: EngineerQueue, as: :pass

  @doc "The room for a restart of the Engineer of a Card (`StateKeeper.EngineerQueue.room/3`)."
  defdelegate restart_room(seen, waiting, card), to: EngineerQueue, as: :room

  @doc "What the Controls page shows (`StateKeeper.Settings.controls/1`)."
  defdelegate controls(queue), to: Settings

  @doc "Saves the Owner's change of the Settings (`StateKeeper.Settings.save/2`)."
  defdelegate save_settings(changes, now), to: Settings, as: :save
end
