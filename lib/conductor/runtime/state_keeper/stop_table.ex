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

  @doc """
  True when the run of `command` with the job's `args` moves a Card from one state to the next
  (`CommandModules.moves_card/0`, conductor#492, conductor#525): its run is the Card's newest Command for
  `StateKeeper.StopView.keep_acted/3` (conductor#496). A Stop Command with
  `label_only` only removes the `Building` label, so it moves no Card: the StateKeeper picks it at each Poller pass for
  a Card with no Engineer, such as a Card that waits for its turn (conductor#538).
  """
  @spec acting_run?(binary(), map()) :: boolean()
  def acting_run?(command, args),
    do: command in CommandModules.moves_card() and args["label_only"] != true

  @doc "The open Stop of each Card, by Card."
  @spec open() :: {:ok, %{binary() => Stop.t()}} | :error
  def open do
    safely("read the open Stops", fn ->
      Map.new(Repo.all(from(stop in Stop, where: is_nil(stop.ended_at))), &{&1.card, &1})
    end)
  end

  @doc "Every Stop that the table keeps, open or ended, for the Punch list (conductor#94) and the lanes (conductor#182)."
  @spec all() :: {:ok, [Stop.t()]} | :error
  def all, do: safely("read the Stops", fn -> Repo.all(Stop) end)

  @doc "Every Stop of the Cards of `cards`, in one read, for the CI wait of the Performance measures (conductor#581)."
  @spec of_cards([binary()]) :: {:ok, [Stop.t()]} | :error
  def of_cards(cards) do
    safely("read the Stops of the merged Cards", fn ->
      Repo.all(from(stop in Stop, where: stop.card in ^cards))
    end)
  end

  @doc """
  The time of each Stop that became a Delay from `from` (included) to `to` (excluded), the oldest first, for the
  Performance measures (conductor#581). The index on `delayed_at` keeps it one short read.
  """
  @spec delayed_between(DateTime.t(), DateTime.t()) :: {:ok, [DateTime.t()]} | :error
  def delayed_between(from, to) do
    safely("read the Delays", fn ->
      Repo.all(
        from(stop in Stop,
          where: stop.delayed_at >= ^from and stop.delayed_at < ^to,
          order_by: stop.delayed_at,
          select: stop.delayed_at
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
  tries, and the error of its last try, as Oban saved it (conductor#284). A job that Oban runs again counts, and a job
  that Oban discarded after its 3 tries counts too, marked `stopped?`, until a newer job of the same Card and Command
  completes (conductor#309). The StateKeeper reads Oban's jobs table as the store's only reader
  (guides/architecture/boundary.md, rule 11).
  """
  @spec failed_cards() :: {:ok, %{binary() => FailedCommands.t()}} | :error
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

  @doc """
  The Command in flight of each Card, by Card: the Command of its oldest job that Oban holds to run or runs, and the
  time that Conductor queued it (conductor#492). Only a Command that moves a Card counts (`CommandModules.moves_card/0`): a
  report of a Delay moves none. A job that waits for its Engineer's turn to end (Oban's snooze) is no Command in
  flight: it waits on the Engineer, not on Conductor. A removal of the `Building` label alone moves no Card either
  (`acting_run?/2`, conductor#538). A Card with a Command in flight is in the state "Conductor acts"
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

  @doc """
  The newest completed Command that moves each Card (`acting_run?/2`), by Card (conductor#533). It gives the Command's
  name and the time that Conductor queued it, the insert time of its job. When that Command starts the Card's Engineer,
  `StateKeeper.StopView` times the start budget from it. So a restart of Conductor keeps the end of that wait.
  """
  @spec newest_done() :: {:ok, %{binary() => {binary(), DateTime.t()}}} | :error
  def newest_done do
    commands = CommandModules.moves_card()

    safely("read the newest Commands that ran", fn ->
      from(job in "oban_jobs",
        where: job.worker == @worker and job.state == "completed",
        where: fragment("json_extract(?, '$.command')", job.args) in ^commands,
        where: fragment("coalesce(json_extract(?, '$.label_only'), 0) = 0", job.args),
        # The newest job wins: Map.new keeps the last value of each key.
        order_by: [asc: job.inserted_at, asc: job.id],
        select:
          {fragment("json_extract(?, '$.card')", job.args),
           fragment("json_extract(?, '$.command')", job.args),
           type(job.inserted_at, :utc_datetime_usec)}
      )
      |> Repo.all()
      |> Map.new(fn {card, command, at} -> {card, {command, DateTime.truncate(at, :second)}} end)
    end)
  end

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
