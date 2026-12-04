defmodule Conductor.Runtime.StateKeeper.StopTable do
  @moduledoc """
  The helper of the StateKeeper that reads and writes the `stops` table, for `StateKeeper.StopRecorder` (conductor#53).
  Only the StopRecorder calls it, so the StateKeeper stays the one owner of the table (guides/architecture/boundary.md,
  rule 11).

  No function raises. A failed read or write (a busy SQLite, for one) gives `:error` and one error line in the log, so
  the StateKeeper and the Poller pass go on, and the next Clock Fact tries again. The changes of one Card go in one
  transaction: the end of its open Stop and the start of the next go together, or neither goes.
  """

  import Ecto.Query, only: [from: 2]

  require Logger

  alias Conductor.Runtime.Storage.Repo
  alias Conductor.Runtime.Storage.Stop

  @doc "The open Stop of each Card, by Card."
  @spec open() :: {:ok, %{String.t() => Stop.t()}} | :error
  def open do
    safely("read the open Stops", fn ->
      Map.new(Repo.all(from(stop in Stop, where: is_nil(stop.ended_at))), &{&1.card, &1})
    end)
  end

  @doc "The Stops of `card`, the oldest start first, with the open Stop last."
  @spec of_card(String.t()) :: {:ok, [Stop.t()]} | :error
  def of_card(card) do
    safely("read the Stops of #{card}", fn ->
      Repo.all(from(stop in Stop, where: stop.card == ^card, order_by: stop.began_at))
    end)
  end

  @doc """
  The Cards of the Commands that failed and that Oban runs again. The StateKeeper reads Oban's jobs table as the store's
  only reader (guides/architecture/boundary.md, rule 11).
  """
  @spec failed_cards() :: {:ok, [String.t()]} | :error
  def failed_cards do
    safely("read the failed Commands", fn ->
      Repo.all(
        from(job in "oban_jobs",
          where: job.worker == "Conductor.Runtime.ObanUniqueJob" and job.state == "retryable",
          select: fragment("json_extract(?, '$.card')", job.args),
          distinct: true
        )
      )
    end)
  end

  @doc "Writes the changes of `Conductor.Core.Stops` to the Stops of `card`, with `open` its open Stop or nil."
  @spec write(String.t(), Stop.t() | nil, list()) :: :ok | :error
  def write(_card, _open, []), do: :ok

  def write(card, open, changes) do
    result =
      safely("record the Stops of #{card}", fn ->
        Repo.transaction(fn -> Enum.each(changes, &write_one(&1, card, open)) end)
      end)

    if result == :error, do: :error, else: :ok
  end

  @doc "Saves `open` as a Delay from `at`: it writes `delayed_at` (conductor#83)."
  @spec delay(Stop.t(), DateTime.t()) :: :ok | :error
  def delay(open, at) do
    result =
      safely("save the Delay of #{open.card}", fn ->
        Repo.update!(Ecto.Changeset.change(open, delayed_at: at))
      end)

    if result == :error, do: :error, else: :ok
  end

  @doc "Deletes the Stops that ended before `oldest`."
  @spec delete_ended_before(DateTime.t()) :: :ok | :error
  def delete_ended_before(oldest) do
    result =
      safely("delete the old Stops", fn ->
        Repo.delete_all(from(stop in Stop, where: stop.ended_at < ^oldest))
      end)

    if result == :error, do: :error, else: :ok
  end

  defp write_one({:end, at, by}, _card, open),
    do: Repo.update!(Ecto.Changeset.change(open, ended_at: at, ended_by: by))

  defp write_one({:start, fields}, card, _open),
    do: Repo.insert!(struct!(Stop, Map.put(fields, :card, card)))

  # `{:ok, result}` of `job`, or `:error` and a log line when it raises.
  defp safely(what, job) do
    {:ok, job.()}
  rescue
    error ->
      Logger.error("The StateKeeper could not #{what}: #{Exception.message(error)}")
      :error
  end
end
