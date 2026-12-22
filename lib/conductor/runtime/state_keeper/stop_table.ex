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

  # The specs name a Card and a Command as `binary()`, not `String.t()`, so the module stays within the limit of its
  # dependencies.
  alias Conductor.Core.FailedCommands
  alias Conductor.Runtime.CommandModules
  alias Conductor.Runtime.StateKeeper.Safely
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.Runtime.Storage.Stop
  alias Ecto.Changeset

  @worker "Conductor.Runtime.ObanUniqueJob"

  @typedoc "One row of the `stops` table."
  @type stop :: Stop.t()

  @doc "The open Stop of each Card, by Card."
  @spec open() :: {:ok, %{binary() => Stop.t()}} | :error
  def open do
    safely("read the open Stops", fn ->
      Map.new(Repo.all(from(stop in Stop, where: is_nil(stop.ended_at))), &{&1.card, &1})
    end)
  end

  @doc "Every Stop that the table keeps, open or ended, for the Punch list (conductor#94)."
  @spec all() :: {:ok, [Stop.t()]} | :error
  def all, do: safely("read the Stops", fn -> Repo.all(Stop) end)

  @doc """
  Every Stop of the Cards of `cards`, in one read, for the lanes (conductor#697) and for the CI rounds and the waits of
  the Performance measures (conductor#581). The index on `card` keeps it one short read.
  """
  @spec of_cards([binary()]) :: {:ok, [Stop.t()]} | :error
  def of_cards(cards) do
    safely("read the Stops of the named Cards", fn ->
      Repo.all(from(stop in Stop, where: stop.card in ^cards))
    end)
  end

  @doc """
  Each Stop that became a Delay from `from` (included) to `to` (excluded), the oldest first, for the Performance
  measures (conductor#581): its Cause and its text, which name its ender (conductor#671), and the time it became a
  Delay. The index on `delayed_at` keeps it one short read.
  """
  @spec delayed_between(DateTime.t(), DateTime.t()) ::
          {:ok, [%{cause: binary(), text: binary() | nil, delayed_at: DateTime.t()}]} | :error
  def delayed_between(from, to) do
    safely("read the Delays", fn ->
      Repo.all(
        from(stop in Stop,
          where: stop.delayed_at >= ^from and stop.delayed_at < ^to,
          order_by: stop.delayed_at,
          select: map(stop, [:cause, :text, :delayed_at])
        )
      )
    end)
  end

  @doc "The Stops of `card`, the oldest start first, with the open Stop last."
  @spec of_card(binary()) :: {:ok, [Stop.t()]} | :error
  def of_card(card) do
    safely("read the Stops of #{card}", fn ->
      Repo.all(from(stop in Stop, where: stop.card == ^card, order_by: stop.began_at))
    end)
  end

  @doc """
  The Commands that failed, by Card: for each Card, the Command of its job that Oban tried last, the number of its
  tries, the error of its last try, as Oban saved it (conductor#284), and the time of that try (`at`). A job that Oban
  runs again counts, and a job that Oban discarded after its 3 tries counts too, marked `stopped?`, until a newer job
  of the same Card and Command completes (conductor#309), or a newer job of the Card of a Command of `starts`, the
  Commands that start its Engineer, completes (conductor#649): a new session of the Engineer supersedes each Command of
  the old one. The StateKeeper reads Oban's jobs table as the store's only reader (guides/architecture/boundary.md,
  rule 11).
  """
  @spec failed_cards([binary()]) :: {:ok, %{binary() => FailedCommands.t()}} | :error
  def failed_cards(starts) do
    safely("read the failed Commands", fn ->
      from(job in "oban_jobs",
        as: :job,
        where: job.worker == @worker,
        where:
          job.state == "retryable" or
            (job.state == "discarded" and not exists(completed_since(starts))),
        order_by: [asc: job.attempted_at, asc: job.id],
        select: %{
          card: fragment("json_extract(?, '$.card')", job.args),
          command: fragment("json_extract(?, '$.command')", job.args),
          tries: job.attempt,
          # Oban's Lite engine saves each entry of `errors` as a JSON text, so the read parses the last one again.
          error: fragment("json_extract(json_extract(?, '$[#-1]'), '$.error')", job.errors),
          stopped?: job.state == "discarded",
          at: type(job.attempted_at, :utc_datetime_usec)
        }
      )
      |> Repo.all()
      # SQLite gives a comparison as 0 or 1.
      |> Enum.map(&%{&1 | stopped?: &1.stopped? in [true, 1]})
      # The job tried last wins: Map.new keeps the last value of each key.
      |> Map.new(&{&1.card, Map.delete(&1, :card)})
    end)
  end

  # The completed jobs of the Card of the parent job `:job` that Oban inserted after it, of its Command (conductor#309)
  # or of a Command of `starts` (conductor#649).
  defp completed_since(starts) do
    from(done in "oban_jobs",
      where:
        done.worker == @worker and done.state == "completed" and done.id > parent_as(:job).id,
      where:
        fragment("json_extract(?, '$.card')", done.args) ==
          fragment("json_extract(?, '$.card')", parent_as(:job).args),
      where:
        fragment("json_extract(?, '$.command')", done.args) ==
          fragment("json_extract(?, '$.command')", parent_as(:job).args) or
          fragment("json_extract(?, '$.command')", done.args) in ^starts,
      select: 1
    )
  end

  @doc """
  The Command in flight of each Card, by Card: the Command of its oldest job that Oban holds to run or runs, and the
  time that Conductor queued it (conductor#492). Only a Command that moves a Card counts (`CommandModules.moves_card/0`): a
  report of a Delay moves none. A job that waits for its Engineer's turn to end (Oban's snooze) is no Command in
  flight: it waits on the Engineer, not on Conductor. A removal of the `Building` label alone moves no Card either
  (conductor#538). A Card with a Command in flight is in the state "Conductor acts"
  (`Conductor.Core.Stops`).
  """
  @spec acting() :: {:ok, %{binary() => %{command: binary(), since: DateTime.t()}}} | :error
  def acting do
    commands = CommandModules.moves_card()

    safely("read the Commands in flight", fn ->
      from(job in "oban_jobs",
        where: job.worker == @worker and job.state in ["available", "executing"],
        where: fragment("json_extract(?, '$.command')", job.args) in ^commands,
        where: fragment("coalesce(json_extract(?, '$.snoozed'), 0) = 0", job.meta),
        where: fragment("coalesce(json_extract(?, '$.label_only'), 0) = 0", job.args),
        # The oldest job wins: Map.new keeps the last value of each key.
        order_by: [desc: job.inserted_at, desc: job.id],
        select:
          {fragment("json_extract(?, '$.card')", job.args),
           fragment("json_extract(?, '$.command')", job.args),
           type(job.inserted_at, :utc_datetime_usec)}
      )
      |> Repo.all()
      |> Map.new(fn {card, command, at} ->
        {card, %{command: command, since: DateTime.truncate(at, :second)}}
      end)
    end)
  end

  @typedoc """
  One completed job of a Command that moves a Card (conductor#545): its Card, its Command, the head of
  a merge, the result text that `ObanUniqueJob.Log` kept (nil for a job of an older release), the time that Conductor
  queued it, and the time of its run: the time of the Clock Fact that `ObanUniqueJob.Log` kept, or for a job of an
  older release the time that Oban completed it; nil for a run before the first Clock Fact.
  """
  @type done :: %{
          card: binary(),
          command: binary(),
          head: binary() | nil,
          result: binary() | nil,
          queued: DateTime.t(),
          at: DateTime.t() | nil
        }

  @doc """
  Each completed job of a Command that moves a Card (`CommandModules.moves_card/0`, conductor#492, conductor#525), the
  oldest completion first (conductor#533, conductor#545). A Stop Command with `label_only` only removes the `Building`
  label, so it moves no Card: the StateKeeper picks it at each Poller pass for a Card with no Engineer (conductor#538). It is the one read of the done Commands: `StateKeeper.StopView` takes the newest Command of each
  Card from it, the start of its Engineer, its merge and the ask to end its session. So a restart of Conductor keeps
  each of them. The jobs of the last 30 days, at most: the Pruner deletes each older job.
  """
  @spec done() :: {:ok, [done()]} | :error
  def done do
    commands = CommandModules.moves_card()

    safely("read the Commands that ran", fn ->
      from(job in "oban_jobs",
        where: job.worker == @worker and job.state == "completed",
        where: fragment("json_extract(?, '$.command')", job.args) in ^commands,
        where: fragment("coalesce(json_extract(?, '$.label_only'), 0) = 0", job.args),
        order_by: [asc: job.completed_at, asc: job.id],
        select: %{
          card: fragment("json_extract(?, '$.card')", job.args),
          command: fragment("json_extract(?, '$.command')", job.args),
          head: fragment("json_extract(?, '$.head')", job.args),
          result: fragment("json_extract(?, '$.result')", job.meta),
          clock: fragment("json_extract(?, '$.at')", job.meta),
          queued: type(job.inserted_at, :utc_datetime_usec),
          at: type(job.completed_at, :utc_datetime_usec)
        }
      )
      |> Repo.all()
      |> Enum.map(&done_job/1)
    end)
  end

  # The time of the run: the Clock's when the job keeps it; the time that Oban completed the job of an older release,
  # which keeps no result; nil for a run before the first Clock Fact, which has no time, and for a job with neither.
  defp done_job(%{clock: clock} = job) do
    at =
      cond do
        is_integer(clock) -> DateTime.from_unix!(clock)
        is_nil(job.result) -> second(job.at)
        true -> nil
      end

    job |> Map.delete(:clock) |> Map.merge(%{queued: second(job.queued), at: at})
  end

  defp second(nil), do: nil
  defp second(at), do: DateTime.truncate(at, :second)

  @doc """
  The end of the newest Stop that ended of each Card, by Card (conductor#492): a new Stop of the Card never starts
  before it, so no two Stops of a Card overlap.
  """
  @spec ended() :: {:ok, %{binary() => DateTime.t()}} | :error
  def ended do
    safely("read the ends of the Stops", fn ->
      from(stop in Stop,
        where: not is_nil(stop.ended_at),
        group_by: stop.card,
        select: {stop.card, max(stop.ended_at)}
      )
      |> Repo.all()
      |> Map.new()
    end)
  end

  @doc "Writes the changes of `Conductor.Core.Stops` to the Stops of `card`, with `open` its open Stop or nil."
  @spec write(binary(), Stop.t() | nil, list()) :: :ok | :error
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
