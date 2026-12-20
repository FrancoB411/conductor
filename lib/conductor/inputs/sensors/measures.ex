defmodule Conductor.Inputs.Sensors.Measures do
  @moduledoc """
  Reads what the Performance measures need from the outside world (conductor#94, conductor#581;
  `Conductor.Core.Measures`), on its own Poller. At each read it asks the StateKeeper for today, from the Owner's
  midnight to the last Clock Fact, and for each due period that is not saved yet: the Owner's day before, and the ISO
  week before. For each one it reads, through the GitHost Adapter, the pull requests that Gitea merged in the period
  and the statuses of master on each merge commit; and through the AI Session Adapter, the prompts of the TechLead chat
  log in the period, of which it keeps those that `Conductor.Core.EngineerState.from/2` names as the Owner's
  (conductor#524). It also reads the page loads of the period that `Conductor.Inputs.PageLoads` keeps
  (conductor#611). It sends them as one `MeasureInputs` Fact. It takes the time from the StateKeeper, never from the
  system: the Clock is the one reader of the time (conductor#126).

  A failed read of the Git host sends nothing: the next read tries the period again. A chat log that cannot be read
  gives the Owner's messages as not measured, so the other measures of the period still count. So does a store of page
  loads that does not answer, for the page loads.
  """

  require Logger

  alias Conductor.Adapters.AISession
  alias Conductor.Adapters.GitHost
  alias Conductor.Core.EngineerState
  alias Conductor.Core.Facts.MeasureInputs
  alias Conductor.Inputs.PageLoads
  alias Conductor.Runtime.StateKeeper

  @doc "Reads and sends the inputs of today and of each due period. A failed read logs one line and sends nothing."
  @spec read() :: :ok
  def read do
    case StateKeeper.measures_due() do
      {:ok, due} ->
        Enum.each(due, &read_period/1)

      {:error, reason} ->
        Logger.error("The Measures Sensor could not read the due periods: #{inspect(reason)}")
    end
  end

  defp read_period(%{period: period, from: from, to: to}) do
    case merges(from, to) do
      {:ok, merges} ->
        fact = %MeasureInputs{
          period: period,
          from: from,
          to: to,
          merges: merges,
          owner_messages: owner_messages(from, to),
          page_loads: page_loads(from, to)
        }

        StateKeeper.update(fact)

      {:error, reason} ->
        Logger.error(
          "The Measures Sensor could not read the merges of #{period}: #{inspect(reason)}"
        )
    end
  end

  # Each merge from `from` (included) to `to` (excluded), the oldest first, with the combined state of master's statuses
  # on its merge commit. The Git host gives each merged pull request that it updated since `from`, with the time of the
  # merge as it writes it, so the Sensor keeps those of the period.
  defp merges(from, to) do
    with {:ok, merged} <- GitHost.merged_since(DateTime.to_iso8601(from)) do
      merged
      |> Enum.flat_map(&within(&1, from, to))
      |> Enum.sort_by(& &1.merged_at, DateTime)
      |> Enum.reduce_while({:ok, []}, &with_ci/2)
    end
  end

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

  # The merges read so far, with `merge` and its `ci`; the first failed read of statuses stops the reads.
  defp with_ci(merge, {:ok, read}) do
    case ci(merge) do
      {:ok, ci} ->
        {:cont, {:ok, read ++ [%{card: merge.card, merged_at: merge.merged_at, ci: ci}]}}

      {:error, reason} ->
        {:halt, {:error, {merge.card, reason}}}
    end
  end

  defp ci(%{merge_commit: nil}), do: {:ok, nil}

  defp ci(%{card: card, merge_commit: commit}) do
    with {:ok, %{ci: ci}} <- GitHost.merge_statuses(card, commit), do: {:ok, ci}
  end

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
