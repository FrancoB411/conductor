defmodule Conductor.Inputs.Sensors.Measures do
  @moduledoc """
  Reads what the Performance measures need from the outside world (conductor#94, conductor#581;
  `Conductor.Core.Measures`), on its own Poller. At each read it asks the StateKeeper for the periods to read. The
  first is the tray's window: the last 24 hours to the last Clock Fact (conductor#619). The others are the due periods
  that are not saved yet: the Owner's day before, and the ISO week before. For each period it reads two things through
  the GitHost Adapter. They are the pull requests that Gitea merged in the period, and the statuses of master on each
  merge commit, with the result of each CI job on it (conductor#671). It also reads, through the AI Session Adapter, the prompts of the TechLead chat log in the period. It
  keeps the prompts that `Conductor.Core.EngineerState.from/2` names as the Owner's (conductor#524). It also reads the
  page loads of the period that `Conductor.Inputs.PageLoads` keeps (conductor#611). It sends them as one
  `MeasureInputs` Fact. It takes the time from the StateKeeper, never from the
  system: the Clock is the one reader of the time (conductor#126).

  With today it also sends the merges of the merge budget (conductor#537). They are the newest 100 merges of
  reversible pull requests of the last 7 days with green CI. Each has the time that Gitea stamped on its green CI and
  on its merge. One read of the Git host gives them and today's merges. The StateKeeper computes the budget from these
  times. So a late read or a restart of Conductor gives the same budget.

  A failed read of the Git host sends nothing: the next read tries the period again. A chat log that cannot be read
  gives the Owner's messages as not measured, so the other measures of the period still count. So does a store of page
  loads that does not answer, for the page loads.
  """

  require Logger

  alias Conductor.Adapters.AISession
  alias Conductor.Adapters.GitHost
  alias Conductor.Core.EngineerState
  alias Conductor.Core.Facts.Card
  alias Conductor.Core.Facts.MeasureInputs
  alias Conductor.Inputs.PageLoads
  alias Conductor.Runtime.StateKeeper

  # The days back, and the newest merges, that the merge budget reads (`Conductor.Core.Stops.merge_budget/1`).
  @budget_days 7
  @budget_merges 100

  @doc "Reads and sends the inputs of today and of each due period. A failed read logs one line and sends nothing."
  @spec read() :: :ok
  def read do
    case StateKeeper.measures_due() do
      # The StateKeeper gives today first.
      {:ok, [today | due]} ->
        read_period(today, DateTime.add(today.to, -@budget_days * 86_400))
        Enum.each(due, &read_period(&1, &1.from))

      {:ok, []} ->
        :ok

      {:error, reason} ->
        Logger.error("The Measures Sensor could not read the due periods: #{inspect(reason)}")
    end
  end

  # Reads the period with the merges from `since` on: those of the period give its measures. Today's read starts
  # 7 days before the period, and gives the merges of the merge budget too.
  defp read_period(%{from: from, to: to} = period, since) do
    with {:ok, read} <- merged(since, to),
         {:ok, merges} <-
           with_ci(Enum.filter(read, &(DateTime.compare(&1.merged_at, from) != :lt))) do
      budget = if since == from, do: [], else: budget(read)
      StateKeeper.update(fact(period, merges, budget))
    else
      {:error, reason} ->
        Logger.error(
          "The Measures Sensor could not read the merges of #{period.period}: #{inspect(reason)}"
        )
    end
  end

  defp fact(%{period: period, from: from, to: to}, merges, budget),
    do: %MeasureInputs{
      period: period,
      from: from,
      to: to,
      merges: merges,
      budget_merges: budget,
      owner_messages: owner_messages(from, to),
      page_loads: page_loads(from, to)
    }

  # Each merge from `from` (included) to `to` (excluded), the oldest first. The Git host gives each merged pull request
  # that it updated since `from`, with the time of the merge as it writes it, so the Sensor keeps those of the period.
  defp merged(from, to) do
    with {:ok, merged} <- GitHost.merged_since(DateTime.to_iso8601(from)),
         do:
           {:ok,
            merged
            |> Enum.flat_map(&within(&1, from, to))
            |> Enum.sort_by(& &1.merged_at, DateTime)}
  end

  # The merges of the merge budget, the newest first: the newest of reversible pull requests with a green time
  # (conductor#537). A Card whose labels the Git host did not give counts as unknown, so it counts in no budget.
  defp budget(merges) do
    for(
      %{green_at: green_at, labels: labels} = merge when is_integer(green_at) and is_list(labels) <-
        Enum.reverse(merges),
      not Card.irreversible?(labels),
      do: %{card: merge.card, green_at: DateTime.from_unix!(green_at), merged_at: merge.merged_at}
    )
    |> Enum.take(@budget_merges)
  end

  # The merges with the combined state of master's statuses on each merge commit, and the result of each CI job on it.
  defp with_ci(merges), do: Enum.reduce_while(merges, {:ok, []}, &with_ci/2)

  # The merge with its time, to the second, as a list of one; none when its time is not in the period or not a time.
  defp within(merge, from, to) do
    with {:ok, at, _offset} <- DateTime.from_iso8601(merge.merged_at),
         at = DateTime.truncate(at, :second),
         true <- DateTime.compare(at, from) != :lt and DateTime.compare(at, to) == :lt do
      [%{merge | merged_at: at}]
    else
      _other -> []
    end
  end

  # The merges read so far, with `merge`, its `ci` and its `jobs`; the first failed read of statuses stops the reads.
  defp with_ci(merge, {:ok, read}) do
    case statuses(merge) do
      {:ok, statuses} ->
        merge = %{
          card: merge.card,
          merged_at: merge.merged_at,
          commit: merge.merge_commit,
          ci: statuses.ci,
          jobs: statuses[:jobs] || %{}
        }

        {:cont, {:ok, read ++ [merge]}}

      {:error, reason} ->
        {:halt, {:error, {merge.card, reason}}}
    end
  end

  defp statuses(%{merge_commit: nil}), do: {:ok, %{ci: nil}}
  defp statuses(%{card: card, merge_commit: commit}), do: GitHost.merge_statuses(card, commit)

  # The time of each prompt of the Owner in the TechLead chat log from `from` (included) to `to` (excluded).
  defp owner_messages(from, to) do
    case AISession.prompts(from, to) do
      {:ok, prompts} ->
        for prompt <- prompts, owner?(prompt.text), do: DateTime.from_unix!(prompt.at)

      {:error, reason} ->
        Logger.error(
          "The Measures Sensor could not read the TechLead chat log: #{inspect(reason)}"
        )

        :not_measured
    end
  end

  # Each page load of the period, as `{start of its hour, seconds}`: `PageLoads` keeps today only.
  defp page_loads(from, to) do
    case PageLoads.between(from, to) do
      {:ok, loads} ->
        loads

      {:error, reason} ->
        Logger.error("The Measures Sensor could not read the page loads: #{inspect(reason)}")
        :not_measured
    end
  end

  defp owner?(text), do: EngineerState.from("UserPromptSubmit", %{"prompt" => text}) == "owner"
end
