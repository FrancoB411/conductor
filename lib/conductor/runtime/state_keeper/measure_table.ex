defmodule Conductor.Runtime.StateKeeper.MeasureTable do
  @moduledoc """
  The helper of the StateKeeper that reads and writes the `measures` table (conductor#94;
  `Conductor.Runtime.Storage.Measure`). Only `StateKeeper.PerformanceRecorder` calls it, and `StateKeeper.EngineerQueue`
  and `StateKeeper.Settings` read the change failure rate (conductor#203), so the StateKeeper stays the one owner of
  the table (guides/architecture/boundary.md, rule 11).

  No function raises (`StateKeeper.Safely`): a failed read or write gives `:error` and one error line in the log, and
  the next pass of the Measures Sensor tries again.
  """

  import Ecto.Query, only: [from: 2]

  alias Conductor.Runtime.StateKeeper.Safely
  alias Conductor.Runtime.Storage.Measure
  alias Conductor.Runtime.Storage.Repo

  # The days that the table keeps the measures of a period.
  @keep_days 400

  @doc "True when the measures of `period` are saved; `:error` when the read fails."
  @spec saved?(String.t()) :: {:ok, boolean()} | :error
  def saved?(period),
    do:
      Safely.run("read the measures of #{period}", fn ->
        Repo.exists?(from(row in Measure, where: row.period == ^period))
      end)

  @doc """
  Saves `measures` (`Conductor.Core.Measures.compute/1`) of `period`, which starts at `from`, at `now`, once: a period
  with saved measures keeps them. Then deletes the measures of the periods that started more than #{@keep_days} days
  before `now`.
  """
  @spec save(String.t(), DateTime.t(), [map()], DateTime.t()) :: :ok | :error
  def save(period, from, measures, now) do
    now = DateTime.truncate(now, :second)

    rows =
      for measure <- measures, do: row(period, DateTime.truncate(from, :second), measure, now)

    Safely.run("save the measures of #{period}", fn ->
      Repo.transaction(fn ->
        Repo.insert_all(Measure, rows, on_conflict: :nothing, conflict_target: [:period, :name])
        oldest = DateTime.add(now, -@keep_days, :day)
        Repo.delete_all(from(row in Measure, where: row.from < ^oldest))
      end)
    end)
    |> done()
  end

  defp row(period, from, measure, now),
    do: %{
      period: period,
      from: from,
      name: measure.name,
      value: %{"v" => stored(measure.value)},
      goal: measure.goal,
      target: target(measure.target),
      saved_at: now
    }

  @doc """
  The saved measures of `period`, or of the newest week for nil: the period and its measures, each with its name,
  value, goal and target, in the order of `Conductor.Core.Measures`. A period with none gives no measures, and before
  the first saved week nil gives no period (conductor#182).
  """
  @spec of(String.t() | nil) :: {:ok, %{period: String.t() | nil, measures: [map()]}} | :error
  def of(period) do
    Safely.run("read the measures", fn ->
      period = period || newest_week()

      rows =
        if period,
          do: Repo.all(from(row in Measure, where: row.period == ^period, order_by: row.id)),
          else: []

      measures =
        for row <- rows,
            do: %{name: row.name, value: row.value["v"], goal: row.goal, target: row.target}

      %{period: period, measures: measures}
    end)
  end

  @doc """
  The saved values of the measures `names` on each day of `days`, in one read (conductor#733): the values by the name of
  their measure, by day. A day with none of them is not in the map.
  """
  @spec of_days([Date.t()], [String.t()]) ::
          {:ok, %{Date.t() => %{String.t() => term()}}} | :error
  def of_days(days, names) do
    periods = Enum.map(days, &Date.to_iso8601/1)

    Safely.run("read the measures of #{length(days)} days", fn ->
      rows =
        Repo.all(from(row in Measure, where: row.period in ^periods and row.name in ^names))

      rows
      |> Enum.group_by(&Date.from_iso8601!(&1.period), &{&1.name, &1.value["v"]})
      |> Map.new(fn {day, values} -> {day, Map.new(values)} end)
    end)
  end

  @doc """
  The change failure rate of the newest saved week (conductor#203): its period and its share of failed merges, or nil
  for a week with no merge, and no period before the first saved week. The Engineer limit follows it.
  """
  @spec failure_rate() :: {:ok, %{period: String.t() | nil, rate: number() | nil}} | :error
  def failure_rate do
    with {:ok, %{period: period, measures: measures}} <- of(nil) do
      rate =
        Enum.find_value(measures, fn
          %{name: "change_failure_rate", value: value} when is_number(value) -> value
          _other -> nil
        end)

      {:ok, %{period: period, rate: rate}}
    end
  end

  defp newest_week,
    do:
      Repo.one(
        from(row in Measure,
          where: like(row.period, "%-W%"),
          order_by: [desc: row.from],
          limit: 1,
          select: row.period
        )
      )

  # The column holds a float since the target of the change failure rate is a share (conductor#581). Each measure has
  # a target.
  defp target(target), do: target * 1.0

  defp stored(:not_measured), do: "not measured"
  defp stored(value), do: value

  defp done({:ok, _result}), do: :ok
  defp done(:error), do: :error
end
