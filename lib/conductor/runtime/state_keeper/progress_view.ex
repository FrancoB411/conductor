defmodule Conductor.Runtime.StateKeeper.ProgressView do
  @moduledoc """
  The helper of the StateKeeper that reads what the Progress page shows and the StateKeeper alone knows
  (conductor#182): the lane of each active Engineer, and the roadmap graph. Only the
  StateKeeper calls it, so the StateKeeper stays the one owner of its tables (guides/architecture/boundary.md, rule 11).

  - `lanes/4`: one lane for each Card in Build or Review whose Engineer runs, by the newest `Engineers` Fact. A Card
    with an open Stop is in the state of its Cause since the start of the Stop. A Card with no open Stop is working:
    since the end of its last Stop, or, with no Stop yet, since the last hook of its Engineer that changed its state
    (`Conductor.Core.EngineerState`). A working Card whose idle Engineer waits on its own background job has
    the words "waiting on its background job" and `job?` (conductor#492): it moves, so its pill stays "Working", the one
    pill of the approved mockup for a Card that moves. Each lane holds `acting`: the Command of its Card that Conductor queued or
    runs, and its start, or nil (`StateKeeper.StopTable.acting/0`, conductor#492). The status pill reads it as data, and
    folds to a dot while it is not nil. Its title comes from the newest `Dependencies` Fact, or from its pull request.
    For the Lane card of conductor#427 it also has the parts of `StateKeeper.LaneParts`: its pill, its total time, its
    ETA, its summary and its pull request.
  - `roadmap/1`: the roadmap graph, through its helper `StateKeeper.RoadmapRecorder`.

  A read that fails gives `:error`; the helper of the table logs it.
  """

  alias Conductor.Core.Stops
  alias Conductor.Runtime.StateKeeper.LaneParts
  alias Conductor.Runtime.StateKeeper.RoadmapRecorder
  alias Conductor.Runtime.StateKeeper.StopTable

  # The columns of a Card whose Engineer works on it.
  @lane_columns ["Build", "Review"]

  @typedoc """
  One lane: the Card, its title (nil when no Fact names it), the Cause of its open Stop (nil while it works) and its
  words, whether its idle Engineer waits on its own background job (`job?`), the Command in flight of its Card
  (`acting`, nil for none), whether the Stop became a Delay, the start of its state (nil when Conductor cannot tell) and its seconds in
  that state at the time of the last Clock Fact.
  """
  @type lane :: %{
          card: String.t(),
          title: String.t() | nil,
          cause: String.t() | nil,
          words: String.t(),
          job?: boolean(),
          acting: %{command: String.t(), since: DateTime.t()} | nil,
          delayed?: boolean(),
          since: DateTime.t() | nil,
          seconds: non_neg_integer() | nil,
          pill: {String.t(), Stops.pill_kind()},
          total: non_neg_integer() | nil,
          eta: String.t() | nil,
          summary: String.t() | nil,
          pr: pos_integer() | nil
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

    with {:ok, stops} <- StopTable.all(),
         {:ok, acting} <- StopTable.acting() do
      by_card = by_card(stops)

      lanes =
        for {card, facts} <- active(cards, running),
            do:
              build(
                card,
                {by_card[card], running[card], acting[card]},
                facts,
                {dependencies, now}
              )

      {:ok, %{now: now, lanes: lanes}}
    end
  end

  # The lane of `card` from its Stops, its Engineer and its Command in flight, with the parts of its Lane card.
  defp build(card, {stops, engineer, acting}, facts, {_dependencies, now} = page),
    do:
      card
      |> lane(stops, engineer, now)
      |> Map.put(:acting, acting)
      |> parts(stops, facts, page)

  # The title of a lane and the parts of its Lane card.
  defp parts(lane, stops, facts, {dependencies, now}),
    do: lane |> titled(facts, dependencies) |> LaneParts.add(stops, facts, now)

  # The Stops of each Card, the oldest start first.
  defp by_card(stops),
    do: stops |> Enum.sort_by(& &1.began_at, DateTime) |> Enum.group_by(& &1.card)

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

  # `stops`, the Stops of `card` (nil for none), the oldest start first, end with its open Stop, if it has one. A Card
  # with no open Stop works since the end of its last Stop, or since its Engineer's last change of state.
  defp lane(card, stops, engineer, now) do
    case List.last(stops || []) do
      %{ended_at: nil} = open ->
        state(card, open.cause, open.delayed_at != nil, open.began_at, now)

      last ->
        card
        |> state(nil, false, (last && last.ended_at) || engineer.at, now)
        |> background(engineer)
    end
  end

  # A working Card whose idle Engineer waits on its own background job (conductor#492).
  defp background(lane, %{hook: "Stop", jobs: jobs}) when is_integer(jobs) and jobs > 0,
    do: %{lane | words: Stops.words(:background), job?: true}

  defp background(lane, _engineer), do: lane

  defp state(card, cause, delayed?, since, now),
    do: %{
      card: card,
      cause: cause,
      words: if(cause, do: Stops.words(cause), else: "working"),
      job?: false,
      delayed?: delayed?,
      since: since,
      seconds: since && max(DateTime.diff(now, since), 0)
    }

  defp titled(lane, facts, dependencies),
    do: Map.put(lane, :title, title(lane.card, facts, dependencies))

  # The title of `card`: from the roadmap milestone, from a Card outside it that a Card of it waits on, from the open
  # Cards on the Board in any repo (conductor#465), or from the Card's pull request.
  defp title(card, facts, dependencies) do
    found = dependencies || %{}

    Enum.find_value(
      [
        [Access.key(:cards, %{}), card, :title],
        [Access.key(:outside, %{}), card],
        [Access.key(:board, %{}), card, :title]
      ],
      &get_in(found, &1)
    ) || get_in(facts, [:pull_request, Access.key(:title)])
  end

  # Cards sort by repo, then by number as a number.
  defp key(card) do
    [repo, number] = String.split(card, "#", parts: 2)
    {repo, String.to_integer(number)}
  end

  @doc "The roadmap graph of `dependencies` (`StateKeeper.RoadmapRecorder.roadmap/1`)."
  defdelegate roadmap(dependencies), to: RoadmapRecorder
end
