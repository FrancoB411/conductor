defmodule Conductor.Inputs.Sensors.Measures do
  @moduledoc """
  Reads what the Performance measures need from the outside world (conductor#94, conductor#581;
  `Conductor.Core.Measures`), on its own Poller. At each read it asks the StateKeeper for the periods to read. The
  first is the tray's window: the last 24 hours to the last Clock Fact (conductor#619). The others are the due periods
  that are not saved yet: the Owner's day before, and the ISO week before. It reads two things through the GitHost
  Adapter. One read gives the pull requests that Gitea merged in all these periods (conductor#722). For each period it
  reads the statuses of master on each merge commit, with the result of each CI job on it (conductor#671). It also
  reads, through the AI Session Adapter, the prompts of the TechLead chat log in the period. It keeps the prompts that `Conductor.Core.EngineerState.from/2` names as the Owner's (conductor#524). It also reads the
  page loads of the period that `Conductor.Inputs.PageLoads` keeps (conductor#611). It reads the texts that the sessions
  wrote in the period: the Card bodies and comments from the Git host, and the TechLead's replies from the chat log
  (conductor#596). `Conductor.Core.ReplyScan.legibility/1` counts each text, and the Sensor keeps the counts, never the
  text. It sends all this as one `MeasureInputs` Fact. It takes the time from the StateKeeper, never from the
  system: the Clock is the one reader of the time (conductor#126).

  With today it also sends the merges of the merge budget (conductor#537). They are the newest 100 merges of
  reversible pull requests of the last 7 days with green CI. Each has the time that Gitea stamped on its green CI and
  on its merge. The same read of the Git host gives them. The StateKeeper computes the budget from these
  times. So a late read or a restart of Conductor gives the same budget.

  A failed read of the Git host sends no Fact of its periods, and `read/0` gives the error, so the loop reads again
  soon (`Conductor.Inputs.PollerPass`, conductor#722). A chat log that cannot be read gives the Owner's messages and
  the texts as not measured, so the other measures of the period still count. So does a store of page loads that does
  not answer, for the page loads.
  """

  require Logger

  alias Conductor.Adapters.AISession
  alias Conductor.Adapters.GitHost
  alias Conductor.Core.EngineerState
  alias Conductor.Core.Facts.Card
  alias Conductor.Core.Facts.MeasureInputs
  alias Conductor.Core.ReplyScan
  alias Conductor.Inputs.PageLoads
  alias Conductor.Runtime.StateKeeper

  # The days back, and the newest merges, that the merge budget reads (`Conductor.Core.Stops.merge_budget/1`).
  @budget_days 7
  @budget_merges 100

  @doc """
  Reads and sends the inputs of today and of each due period. A failed read of the statuses or the texts of a
  period logs one line and sends nothing for that period, and the other periods still go. A failed read of the merges
  logs one line and sends nothing. The result is then the first error. With no period, before the first Clock
  Fact, it reads nothing: `{:error, :no_clock}`.
  """
  @spec read() :: :ok | {:error, term()}
  def read do
    case StateKeeper.measures_due() do
      {:ok, [_today | _due] = periods} ->
        read_periods(periods)

      {:ok, []} ->
        {:error, :no_clock}

      {:error, reason} ->
        failed("the due periods", reason)
    end
  end

  # Reads the merges of all the periods at once, then sends the Fact of each period. The StateKeeper gives today first.
  defp read_periods([today | due]) do
    since = since(today, due)

    case merged(since, today.to) do
      {:ok, merges} ->
        first_error([
          send_period(today, merges, budget(merges, today)) | send_due(due, merges)
        ])

      {:error, reason} ->
        failed("the merges since #{since}", reason)
    end
  end

  # The merges start with those of the merge budget, or at the start of an earlier due period.
  defp since(today, due),
    do: Enum.min([budget_from(today) | Enum.map(due, & &1.from)], DateTime)

  defp first_error(results), do: Enum.find(results, :ok, &(&1 != :ok))

  defp send_due(due, merges), do: Enum.map(due, &send_period(&1, merges, []))

  defp send_period(period, merges, budget) do
    with {:merges, {:ok, merges}} <-
           {:merges, merges |> between(period.from, period.to) |> GitHost.read_each(&with_ci/1)},
         {:texts, {:ok, texts}} <- {:texts, GitHost.texts(period.from, period.to)} do
      StateKeeper.update(fact(period, merges, budget, texts))
    else
      {what, {:error, reason}} -> failed("the #{what} of #{period.period}", reason)
    end
  end

  defp failed(what, reason) do
    Logger.error("The Measures Sensor could not read #{what}: #{inspect(reason)}")
    {:error, reason}
  end

  defp fact(%{period: period, from: from, to: to}, merges, budget, texts),
    do: %MeasureInputs{
      period: period,
      from: from,
      to: to,
      merges: merges,
      budget_merges: budget,
      owner_messages: owner_messages(from, to),
      page_loads: page_loads(from, to),
      texts: counts(texts, AISession.replies(from, to))
    }

  # Each merge from `from` (included) to `to` (excluded), the oldest first. The Git host gives each merged pull request
  # that it updated since `from`, with the time of the merge as it writes it.
  defp merged(from, to) do
    with {:ok, merged} <- GitHost.merged_since(DateTime.to_iso8601(from)),
         do:
           {:ok,
            merged
            |> Enum.flat_map(&with_time/1)
            |> between(from, to)
            |> Enum.sort_by(& &1.merged_at, DateTime)}
  end

  # The merges of the merge budget, the newest first: the newest of reversible pull requests with a green time
  # (conductor#537). A Card whose labels the Git host did not give counts as unknown, so it counts in no budget.
  defp budget(merges, today) do
    for(
      %{green_at: green_at, labels: labels} = merge when is_integer(green_at) and is_list(labels) <-
        merges |> between(budget_from(today), today.to) |> Enum.reverse(),
      not Card.irreversible?(labels),
      do: %{card: merge.card, green_at: DateTime.from_unix!(green_at), merged_at: merge.merged_at}
    )
    |> Enum.take(@budget_merges)
  end

  defp budget_from(today), do: DateTime.add(today.to, -@budget_days * 86_400)

  # The merge with its time, to the second, as a list of one; none when its time is not a time.
  defp with_time(merge) do
    case DateTime.from_iso8601(merge.merged_at) do
      {:ok, at, _offset} -> [%{merge | merged_at: DateTime.truncate(at, :second)}]
      _other -> []
    end
  end

  # The merges from `from` (included) to `to` (excluded).
  defp between(merges, from, to) do
    Enum.filter(
      merges,
      &(DateTime.compare(&1.merged_at, from) != :lt and DateTime.compare(&1.merged_at, to) == :lt)
    )
  end

  # `merge` with the combined state of master's statuses on its merge commit, and the result of each CI job on it.
  defp with_ci(merge) do
    case statuses(merge) do
      {:ok, statuses} ->
        {:ok,
         %{
           card: merge.card,
           merged_at: merge.merged_at,
           commit: merge.merge_commit,
           ci: statuses.ci,
           jobs: statuses[:jobs] || %{}
         }}

      {:error, reason} ->
        {:error, {merge.card, reason}}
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

  # The counts of each text of the Git host and of each reply of the TechLead (conductor#596). With no replies, the count
  # would miss a writer, so the texts are not measured. The counts go oldest first, whatever the order of the Git host:
  # a new order of the same texts is no change of the Fact (`Conductor.Core.Measures.changed/2`).
  defp counts(texts, {:ok, replies}) do
    counts =
      for %{at: at, text: text} <- texts ++ replies do
        %{sentences: sentences, breaks: breaks} = ReplyScan.legibility(text)
        {at, sentences, breaks}
      end

    for {at, sentences, breaks} <- Enum.sort(counts),
        do: {DateTime.from_unix!(at), sentences, breaks}
  end

  defp counts(_texts, {:error, reason}) do
    Logger.error("The Measures Sensor could not read the TechLead's replies: #{inspect(reason)}")
    :not_measured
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
