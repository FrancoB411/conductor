defmodule Conductor.Runtime.StateKeeper.PerformanceRecorder do
  @moduledoc """
  The helper of the StateKeeper that records and reads how well Conductor works (conductor#94). It gives the green time
  of each Card in Review and the merge budget (`Conductor.Core.Stops.merge_budget/1`), from the times that Gitea
  stamped (conductor#537). It gives the Punch list of the Stops (`Conductor.Core.PunchList`), and the nine Performance
  measures (`Conductor.Core.Measures`, conductor#581). It computes those of the last 24 hours by the hour at each read
  (conductor#619), from the newest today `MeasureInputs` Fact in memory. It computes those of each due day and week
  once, and `StateKeeper.MeasureTable` saves them. It records each failed Deploy for the change failure rate
  (conductor#671). Only the StateKeeper's helpers call it, so the StateKeeper stays
  the one owner of the tables (guides/architecture/boundary.md, rule 11). Each function takes the time of the last
  Clock Fact from its caller. A failed read or write gives `:error`; its table logs it.
  """

  alias Conductor.Core.Measures
  alias Conductor.Core.PunchList
  alias Conductor.Core.Stops
  alias Conductor.Runtime.StateKeeper.MeasureReads
  alias Conductor.Runtime.StateKeeper.MeasureTable
  alias Conductor.Runtime.StateKeeper.ProgressView
  alias Conductor.Runtime.StateKeeper.RoadmapRecorder
  alias Conductor.Runtime.StateKeeper.StopTable

  @typedoc """
  The `MeasuresChanged` Event of a new today Fact (conductor#582). The type names it by its field `period`, so the
  module stays within the limit of its dependencies.
  """
  @type event :: %{required(:period) => binary(), optional(atom()) => term()}

  @doc """
  The green time of each Card of `cards`, the StateKeeper's Cards, whose CI is green. It is the time that Gitea stamped
  on its green CI, from its `PullRequest` Fact. And the merge budget, from the merges of `today`, the today
  `MeasureInputs` Fact kept (conductor#537): the seconds from green CI to merge of each one. Before the first today Fact, such as after a
  restart, the budget is `:unknown`. Then no `merge-not-run` Stop starts until the Measures Sensor reads Gitea again.
  """
  @spec merge_waits(map(), struct() | nil) ::
          %{green: %{binary() => DateTime.t()}, merge_budget: pos_integer() | :unknown}
  def merge_waits(cards, today) do
    green =
      for {card, %{facts: %{pull_request: %{green_at: at}}}} <- cards,
          is_integer(at),
          into: %{},
          do: {card, DateTime.from_unix!(at)}

    %{green: green, merge_budget: budget(today)}
  end

  defp budget(nil), do: :unknown

  defp budget(today) do
    today.budget_merges
    |> Enum.map(&max(DateTime.diff(&1.merged_at, &1.green_at), 0))
    |> Stops.merge_budget()
  end

  @doc """
  The Punch list of every Stop that the table keeps at `now`: the time, and each Cause once, the most total time first.
  No Cause before the first Clock Fact (`now` nil).
  """
  @spec punch_list(DateTime.t() | nil) ::
          {:ok, %{at: DateTime.t() | nil, causes: [PunchList.entry()]}} | :error
  def punch_list(nil), do: {:ok, %{at: nil, causes: []}}

  def punch_list(now) do
    with {:ok, stops} <- StopTable.all(),
         do: {:ok, %{at: now, causes: PunchList.rank(stops, now)}}
  end

  @doc """
  The periods that the Measures Sensor reads at `now`. The first is the tray's window, the last 24 hours
  (`Conductor.Core.Measures.today/1`). Then come the periods whose measures are due at `now`
  (`Conductor.Core.Measures.due/1`) and not saved yet. It gives none before the first Clock Fact (`now` nil).
  """
  @spec measures_due(DateTime.t() | nil) :: {:ok, [Measures.period()]} | :error
  def measures_due(nil), do: {:ok, []}

  def measures_due(now) do
    Enum.reduce_while(Measures.due(now), {:ok, [Measures.today(now)]}, fn period, {:ok, due} ->
      case MeasureTable.saved?(period.period) do
        {:ok, true} -> {:cont, {:ok, due}}
        {:ok, false} -> {:cont, {:ok, due ++ [period]}}
        :error -> {:halt, :error}
      end
    end)
  end

  @doc """
  Records `fact`, a `MeasureInputs` Fact, at `now`, with `today`, the today Fact kept before: `{result, today,
  events}`. A Fact of a due period is computed and saved, and `today` stays. A Fact of the tray's window, which has not
  ended, becomes the new today Fact. It gives a `MeasuresChanged` Event when it holds a new window, a new merge or a new
  Owner line (`Conductor.Core.Measures.changed/2`, conductor#582). A Fact of no due period and not of the window is
  dropped. `:error` before the first Clock Fact (`now` nil), or when the save fails.
  """
  @spec record_measures(struct() | nil, DateTime.t() | nil, struct()) ::
          {:ok | :error, struct() | nil, [event()]}
  def record_measures(today, nil, _fact), do: {:error, today, []}

  def record_measures(today, now, fact) do
    period = %{period: fact.period, from: fact.from, to: fact.to}

    cond do
      period in Measures.due(now) -> {save(fact, now), today, []}
      fact.period == Measures.today(now).period -> {:ok, fact, Measures.changed(today, fact)}
      true -> {:ok, today, []}
    end
  end

  defp save(fact, now) do
    with {:ok, inputs} <- MeasureReads.inputs(fact, fact.to),
         do: MeasureTable.save(fact.period, fact.from, Measures.compute(inputs), now)
  end

  @doc """
  The measures of the last 24 hours at `now`, hour by hour (conductor#619). It gives the period and each hour of the
  window (`Conductor.Core.Measures.today/1` and `hourly/2`). It reads them from `today`, the today Fact kept.

  It uses the kept Fact while that Fact covers the start of the window. So the tray stays full from a new hour to the
  next read of the Measures Sensor. The merges and Owner lines of the Fact before the window do not count. The
  StateKeeper's tables add the starts of the merged Cards, their Stops and the Delays of the window. It gives no hour
  before the first Clock Fact, and none before the Measures Sensor reads the window.
  """
  @spec today(struct() | nil, DateTime.t() | nil) ::
          {:ok, %{period: binary() | nil, hours: [Measures.point()]}} | :error
  def today(_today, nil), do: {:ok, %{period: nil, hours: []}}

  def today(today, now) do
    window = Measures.today(now)

    if covers?(today, window) do
      with {:ok, inputs} <- MeasureReads.inputs(%{today | from: window.from}, now),
           do: {:ok, %{period: window.period, hours: Measures.hourly(inputs, now)}}
    else
      {:ok, %{period: window.period, hours: []}}
    end
  end

  # The kept Fact covers the start of the window when three things are true. It is a Fact of the window. Its read
  # starts at the start of the window or before it. Its read ends after that start.
  defp covers?(%{period: period, from: from, to: to}, %{period: period, from: start}),
    do: DateTime.compare(from, start) != :gt and DateTime.compare(to, start) == :gt

  defp covers?(_today, _window), do: false

  @doc "Records the failed Deploy of a `DeployFailed` Fact (`StateKeeper.MeasureReads.record_failed_deploy/2`)."
  defdelegate record_failed_deploy(fact, now), to: MeasureReads

  @doc "The saved measures of `period`, or of the newest week for nil (`StateKeeper.MeasureTable.of/1`)."
  defdelegate measures(period), to: MeasureTable, as: :of

  @doc """
  The Cards merged on each full day of the last month before `now`, the oldest first (conductor#733;
  `Conductor.Core.Measures.full_days/1` and `cards_per_day/2`), from the saved measures. A day with none has nil. It gives no
  day before the first Clock Fact.
  """
  @spec cards_per_day(DateTime.t() | nil) :: {:ok, [Measures.day_count()]} | :error
  def cards_per_day(nil), do: {:ok, []}

  def cards_per_day(now) do
    days = Measures.full_days(now)

    with {:ok, saved} <- MeasureTable.of_days(days, ["cards_merged", "deploy_frequency"]),
         do: {:ok, Measures.cards_per_day(days, saved)}
  end

  @typedoc "One lane of the Progress page (conductor#182)."
  @type lane :: ProgressView.lane()

  @doc "The title of a Card (`StateKeeper.ProgressView.title/3`)."
  defdelegate title(card, facts, dependencies), to: ProgressView

  @doc "The lanes of the Progress page (`StateKeeper.ProgressView.lanes/4`)."
  defdelegate lanes(cards, engineers, dependencies, now), to: ProgressView

  @doc "The roadmap graph of the newest `Dependencies` Fact (`StateKeeper.RoadmapRecorder.roadmap/1`)."
  defdelegate roadmap(dependencies), to: RoadmapRecorder
end
