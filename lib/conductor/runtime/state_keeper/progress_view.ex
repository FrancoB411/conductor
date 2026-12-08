defmodule Conductor.Runtime.StateKeeper.ProgressView do
  @moduledoc """
  The helper of the StateKeeper that reads what the Progress page shows and the StateKeeper alone knows
  (conductor#182): the lane of each active Engineer, and the daily burn-down of the roadmap milestone. Only the
  StateKeeper calls it, so the StateKeeper stays the one owner of its tables (guides/architecture/boundary.md, rule 11).

  - `lanes/4`: one lane for each Card in Build or Review whose Engineer runs, by the newest `Engineers` Fact. A Card
    with an open Stop is in the state of its Cause since the start of the Stop. A Card with no open Stop is working:
    since the end of its last Stop, or, with no Stop yet, since the last hook of its Engineer that changed its state
    (`Conductor.Core.EngineerState`). Its title comes from the newest `Dependencies` Fact, or from its pull request.
  - `roadmap/1`, `count/3` and `burn_down/0`: the roadmap graph and the daily burn-down of the roadmap milestone,
    through its helper `StateKeeper.RoadmapRecorder`.

  A read that fails gives `:error`; the helper of the table logs it.
  """

  alias Conductor.Core.Stops
  alias Conductor.Runtime.StateKeeper.RoadmapRecorder
  alias Conductor.Runtime.StateKeeper.StopTable

  # The columns of a Card whose Engineer works on it.
  @lane_columns ["Build", "Review"]

  @typedoc """
  One lane: the Card, its title (nil when no Fact names it), the Cause of its open Stop (nil while it works) and its
  words, whether the Stop became a Delay, the start of its state (nil when Conductor cannot tell) and its seconds in
  that state at the time of the last Clock Fact.
  """
  @type lane :: %{
          card: String.t(),
          title: String.t() | nil,
          cause: String.t() | nil,
          words: String.t(),
          delayed?: boolean(),
          since: DateTime.t() | nil,
          seconds: non_neg_integer() | nil
        }

  @doc """
  The lanes of `cards`, the StateKeeper's Cards, at `now`, the time of the last Clock Fact, with `engineers`, the
  running Engineers with the state of their sessions, and `dependencies`, the newest `Dependencies` Fact or nil. The
  Card of the lowest number comes first; before the first Clock Fact there is no lane. It gives `now` with the lanes,
  so a reader counts the time of each to-do item from the same Clock.
  """
  @spec lanes(map(), list(), map() | nil, DateTime.t() | nil) ::
          {:ok, %{now: DateTime.t() | nil, lanes: [lane()]}} | :error
  def lanes(_cards, _engineers, _dependencies, nil), do: {:ok, %{now: nil, lanes: []}}

  def lanes(cards, engineers, dependencies, now) do
    running = Map.new(engineers, &{&1.card, &1})

    with {:ok, open} <- StopTable.open(),
         {:ok, lanes} <- each(active(cards, running), &lane(&1, open, running, now)) do
      {:ok,
       %{now: now, lanes: for({lane, facts} <- lanes, do: titled(lane, facts, dependencies))}}
    end
  end

  # The Cards in Build or Review whose Engineer runs, each with its Facts, the lowest number first.
  defp active(cards, running) do
    for(
      {card, %{facts: %{column: column} = facts}} <- cards,
      column in @lane_columns,
      Map.has_key?(running, card),
      do: {card, facts}
    )
    |> Enum.sort_by(fn {card, _facts} -> key(card) end)
  end

  defp lane({card, facts}, open, running, now) do
    with {:ok, lane} <- state_of(card, open[card], running[card], now), do: {:ok, {lane, facts}}
  end

  # A Card with no open Stop works since the end of its last Stop, or since its Engineer's last change of state.
  defp state_of(card, nil, engineer, now) do
    with {:ok, stops} <- StopTable.of_card(card),
         do: {:ok, state(card, nil, false, ended(List.last(stops)) || engineer.at, now)}
  end

  defp state_of(card, stop, _engineer, now),
    do: {:ok, state(card, stop.cause, stop.delayed_at != nil, stop.began_at, now)}

  defp ended(%{ended_at: ended}), do: ended
  defp ended(nil), do: nil

  defp state(card, cause, delayed?, since, now),
    do: %{
      card: card,
      cause: cause,
      words: if(cause, do: Stops.words(cause), else: "working"),
      delayed?: delayed?,
      since: since,
      seconds: since && max(DateTime.diff(now, since), 0)
    }

  defp titled(lane, facts, dependencies),
    do: Map.put(lane, :title, title(lane.card, facts, dependencies))

  # `fun` on each item of `items`, in order: `{:ok, results}`, or `:error` at the first failed read.
  defp each(items, fun) do
    Enum.reduce_while(Enum.reverse(items), {:ok, []}, fn item, {:ok, done} ->
      case fun.(item) do
        {:ok, result} -> {:cont, {:ok, [result | done]}}
        :error -> {:halt, :error}
      end
    end)
  end

  # The title of `card`: from the roadmap milestone, from a Card outside it that a Card of it waits on, or from the
  # Card's pull request.
  defp title(card, facts, dependencies) do
    get_in(dependencies || %{}, [Access.key(:cards, %{}), card, :title]) ||
      get_in(dependencies || %{}, [Access.key(:outside, %{}), card]) ||
      get_in(facts, [:pull_request, Access.key(:title)])
  end

  # Cards sort by repo, then by number as a number.
  defp key(card) do
    case String.split(card, "#", parts: 2) do
      [repo, number] -> {repo, String.to_integer(number)}
      [name] -> {name, 0}
    end
  end

  @doc "The roadmap graph of `dependencies` (`StateKeeper.RoadmapRecorder.roadmap/1`)."
  defdelegate roadmap(dependencies), to: RoadmapRecorder

  @doc "Saves the row of the burn-down of the day of `now` when it is due (`StateKeeper.RoadmapRecorder.count/3`)."
  defdelegate count(counted_on, now, dependencies), to: RoadmapRecorder

  @doc "Each saved day of the burn-down, the oldest first (`StateKeeper.RoadmapRecorder.burn_down/0`)."
  defdelegate burn_down(), to: RoadmapRecorder
end
