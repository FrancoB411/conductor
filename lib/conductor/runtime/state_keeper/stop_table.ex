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

  alias Conductor.Core.FailedCommands
  alias Conductor.Runtime.StateKeeper.Safely
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.Runtime.Storage.Stop
  alias Ecto.Changeset

  @worker "Conductor.Runtime.ObanUniqueJob"

  @typedoc "One row of the `stops` table."
  @type stop :: Stop.t()

  @doc "The open Stop of each Card, by Card."
  @spec open() :: {:ok, %{String.t() => Stop.t()}} | :error
  def open do
    safely("read the open Stops", fn ->
      Map.new(Repo.all(from(stop in Stop, where: is_nil(stop.ended_at))), &{&1.card, &1})
    end)
  end

  @doc "Every Stop that the table keeps, open or ended, for the Punch list (conductor#94) and the lanes (conductor#182)."
  @spec all() :: {:ok, [Stop.t()]} | :error
  def all, do: safely("read the Stops", fn -> Repo.all(Stop) end)

  @doc "The Stops that ended from `from` (included) to `to` (excluded), for the Performance measures (conductor#94)."
  @spec ended_between(DateTime.t(), DateTime.t()) :: {:ok, [Stop.t()]} | :error
  def ended_between(from, to) do
    safely("read the Stops", fn ->
      Repo.all(from(stop in Stop, where: stop.ended_at >= ^from and stop.ended_at < ^to))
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
  The Commands that failed, by Card: for each Card, the Command of its job that Oban tried last, the number of its
  tries, and the error of its last try, as Oban saved it (conductor#284). A job that Oban runs again counts, and a job
  that Oban discarded after its 3 tries counts too, marked `stopped?`, until a newer job of the same Card and Command
  completes (conductor#309). The StateKeeper reads Oban's jobs table as the store's only reader
  (guides/architecture/boundary.md, rule 11).
  """
  @spec failed_cards() :: {:ok, %{String.t() => FailedCommands.t()}} | :error
  def failed_cards do
    safely("read the failed Commands", fn ->
      from(job in "oban_jobs",
        as: :job,
        where: job.worker == @worker,
        where:
          job.state == "retryable" or
            (job.state == "discarded" and not exists(completed_since())),
        order_by: [asc: job.attempted_at, asc: job.id],
        select: %{
          card: fragment("json_extract(?, '$.card')", job.args),
          command: fragment("json_extract(?, '$.command')", job.args),
          tries: job.attempt,
          # Oban's Lite engine saves each entry of `errors` as a JSON text, so the read parses the last one again.
          error: fragment("json_extract(json_extract(?, '$[#-1]'), '$.error')", job.errors),
          stopped?: job.state == "discarded"
        }
      )
      |> Repo.all()
      # SQLite gives a comparison as 0 or 1.
      |> Enum.map(&%{&1 | stopped?: &1.stopped? in [true, 1]})
      # The job tried last wins: Map.new keeps the last value of each key.
      |> Map.new(&{&1.card, Map.delete(&1, :card)})
    end)
  end

  # The completed jobs of the Card and the Command of the parent job `:job` that Oban inserted after it (conductor#309).
  defp completed_since do
    from(done in "oban_jobs",
      where:
        done.worker == @worker and done.state == "completed" and done.id > parent_as(:job).id,
      where:
        fragment("json_extract(?, '$.card')", done.args) ==
          fragment("json_extract(?, '$.card')", parent_as(:job).args),
      where:
        fragment("json_extract(?, '$.command')", done.args) ==
          fragment("json_extract(?, '$.command')", parent_as(:job).args),
      select: 1
    )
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
        Repo.update!(Changeset.change(open, delayed_at: at))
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
    do: Repo.update!(Changeset.change(open, ended_at: at, ended_by: by))

  defp write_one({:text, text}, _card, open),
    do: Repo.update!(Changeset.change(open, text: text))

  defp write_one({:start, fields}, card, _open),
    do: Repo.insert!(struct!(Stop, Map.put(fields, :card, card)))

  defp safely(what, job), do: Safely.run(what, job)
end
