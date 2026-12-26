defmodule Conductor.Runtime.StateKeeper.ToDoRecorder do
  @moduledoc """
  The helper of `StateKeeper.StopRecorder` that follows the TechLead's to-do list in the TechLead's session
  (conductor#275), with the pure rules of `Conductor.Core.ToDoReads`. Only the StopRecorder calls it.

  - At each Clock Fact (`clock/3`) it reads the TechLead's list (`StateKeeper.ToDoView.to_do/2`), and gives the
    `ToDoChanged` Event of a list to type, and one `StopChanged` Event (`:not_acknowledged`) of the key
    `tech-lead` for all the items that the TechLead did not read `ack_within` seconds after they joined the TechLead's
    list, at most one in 6 hours (conductor#782). Its comment names each item. At its first Clock Fact it reads back the
    time of the last such alert (the row `report_delay` of the key `tech-lead`) and the key of
    each Wait that the TechLead read from the Action log (`read_keys/1`, `Conductor.Core.ToDoReads.restore/2`,
    conductor#534), so a restart does not ask the TechLead again, nor alert the Owner, for a Wait that the TechLead
    read. The StateKeeper deletes each row older than 30 days, so that read gets at most the rows of 30 days.
  - At each run of `tell_tech_lead` that the Action log gets (`typed/3`) it marks the list as typed, when the run ended
    `done`.
  - At each `Engineers` Fact (`line/3`) it reads the TechLead's state line, and writes each list that the TechLead read
    into the Action log of the key `tech-lead` (`StateKeeper.ActionTable`), at the time of the `Stop` of its turn. The
    result is `read <fingerprint>` on its first line, then the key of each Wait of the list that needs action, one on
    each line.
  - It gives the `not-acknowledged` items of the Owner's list (`owner_items/2`).
  - `to_do/2` and `put_read/2`: the to-do list of a Role and the reads of each pull Sensor, from its helper
    `StateKeeper.ToDoView`, for the StopRecorder.
  - `put_capacity/2`: the state of each capacity signal, from `StateKeeper.ToDoView` too (conductor#669). `put_ci/3` and
    `ci_held/2` do the same for the runs of CI (conductor#670), and `ci_hours/2` for its last 24 hours (conductor#732).

  `ack_within` is the setting `config :conductor, :ack_within`, in seconds: 600 in config/config.exs.
  """

  alias Conductor.Core.Events.StopChanged
  alias Conductor.Core.Events.ToDoChanged
  alias Conductor.Core.ToDoReads
  alias Conductor.Runtime.StateKeeper.ActionTable
  alias Conductor.Runtime.StateKeeper.ToDoView

  # The key of the TechLead's entries in the Action log, as the TechLead's Commands name it.
  @key "tech-lead"

  @typedoc "An Event of the TechLead's list at a Clock Fact."
  @type event :: ToDoChanged.t() | StopChanged.t()

  @typedoc """
  What the helper keeps: the rules' value, the TechLead's newest state line, and whether it read back the last list
  read.
  """
  @type t :: %{reads: ToDoReads.t(), line: ToDoReads.line(), restored: boolean()}

  @typedoc "The Role of a to-do list (`StateKeeper.ToDoView`)."
  @type role :: ToDoView.role()

  @typedoc "One item of a to-do list (`StateKeeper.ToDoView`)."
  @type item :: ToDoView.item()

  @typedoc "The reads of each pull Sensor, for the Owner's list (`StateKeeper.ToDoView`, conductor#205)."
  @type sensor_reads :: ToDoView.sensor_reads()

  @doc "Puts the result of one read of a pull Sensor into `reads` (`StateKeeper.ToDoView.put_read/2`)."
  defdelegate put_read(reads, read), to: ToDoView

  @typedoc "The state of each capacity signal (`StateKeeper.ToDoView`, conductor#669)."
  @type capacity :: ToDoView.capacity()

  @doc "Puts the capacity signals of `fact` into `kept` (`StateKeeper.ToDoView.put_capacity/2`)."
  defdelegate put_capacity(kept, fact), to: ToDoView

  @typedoc "What is kept of CI (`StateKeeper.ToDoView`, conductor#670)."
  @type ci :: ToDoView.ci()

  @doc "What to keep of CI before its first Fact (`StateKeeper.ToDoView.new_ci/0`)."
  defdelegate new_ci(), to: ToDoView

  @doc "Puts the runs of `fact` into `kept` at `now` (`StateKeeper.ToDoView.put_ci/3`)."
  defdelegate put_ci(kept, fact, now), to: ToDoView

  @doc "What the CI Sensor must know before a read (`StateKeeper.ToDoView.ci_held/2`)."
  defdelegate ci_held(kept, now), to: ToDoView

  @doc "The last 24 hours of CI (`StateKeeper.ToDoView.ci_hours/2`)."
  defdelegate ci_hours(kept, now), to: ToDoView

  @doc "The to-do list of `role` (`StateKeeper.ToDoView.to_do/2`)."
  defdelegate to_do(stops, role), to: ToDoView

  @doc "What the helper keeps before its first Fact."
  @spec new() :: t()
  def new, do: %{reads: ToDoReads.new(), line: nil, restored: false}

  @doc "Marks that the Board Sensor read the Board since the start (`Conductor.Core.ToDoReads.board_read/1`)."
  @spec board_read(t()) :: t()
  def board_read(to_do), do: %{to_do | reads: ToDoReads.board_read(to_do.reads)}

  @doc """
  At a Clock Fact at `now`, with `stops` what the StopRecorder keeps: the new value, and the Events of the TechLead's
  list. A read of the list that fails changes nothing, and the next Clock Fact tries again.
  """
  @spec clock(t(), map(), DateTime.t()) :: {t(), [event()]}
  def clock(to_do, stops, now) do
    to_do = restore(to_do)

    case ToDoView.to_do(%{stops | now: now}, :tech_lead) do
      {:ok, items} ->
        {reads, changed, late} =
          ToDoReads.clock(to_do.reads, items, to_do.line, {now, ack_within()})

        {%{to_do | reads: reads}, changed ++ alert(late, now)}

      :error ->
        {to_do, []}
    end
  end

  # The keys that the TechLead read and the time of the last alert, from the Action log, once. A read that fails tries
  # again at the next Clock Fact.
  defp restore(%{restored: true} = to_do), do: to_do

  defp restore(to_do) do
    case ActionTable.of_card(@key) do
      {:ok, actions} ->
        reads =
          to_do.reads
          |> ToDoReads.restore(read_keys(actions))
          |> ToDoReads.told(told_at(actions))

        %{to_do | reads: reads, restored: true}

      :error ->
        to_do
    end
  end

  # The key of each Wait that the TechLead read, from `actions`, the Action log of `tech-lead`: each line after the
  # first of each `read_to_do` row. A row of the form before conductor#534 holds the fingerprint only, so it gives no
  # key.
  defp read_keys(actions) do
    for %{command: "read_to_do", result: "read " <> result} <- actions,
        key <- tl(String.split(result, "\n")),
        do: key
  end

  # The time of the newest alert that the TechLead does not answer, from `actions`; nil for none.
  defp told_at(actions),
    do: Enum.find_value(Enum.reverse(actions), &(&1.command == "report_delay" and &1.at)) || nil

  # The one alert of `late`, the items that the TechLead did not see in time (conductor#782): none for no item.
  defp alert([], _now), do: []

  defp alert(late, now) do
    event = %StopChanged{
      card: @key,
      stop: nil,
      change: :not_acknowledged,
      at: DateTime.to_iso8601(now)
    }

    [struct!(event, ToDoReads.alert(late))]
  end

  @doc "The value after `entry`, one run of a Command for the Action log, at `now`: a run of `tell_tech_lead` that typed."
  @spec typed(t(), map(), DateTime.t()) :: t()
  def typed(
        to_do,
        %{card: @key, command: "tell_tech_lead", result: "done", fingerprint: fingerprint},
        now
      )
      when is_binary(fingerprint),
      do: %{to_do | reads: ToDoReads.typed(to_do.reads, fingerprint, now)}

  def typed(to_do, _entry, _now), do: to_do

  @doc """
  The value after `line`, the TechLead's state line of an `Engineers` Fact (nil for none). Each list that it shows read
  goes into the Action log, at the time of the `Stop` of the TechLead's turn.
  """
  @spec line(t(), ToDoReads.line()) :: t()
  def line(to_do, line) do
    {reads, read} = ToDoReads.line(to_do.reads, line)
    for list <- read, do: log_read(list)
    %{to_do | reads: reads, line: line}
  end

  # A failed write logs one error line (`StateKeeper.ActionTable`): the list counts as read all the same.
  defp log_read(%{fingerprint: fingerprint, keys: keys, at: at}),
    do:
      ActionTable.write(
        %{
          card: @key,
          command: "read_to_do",
          reason: "The TechLead's turn of its to-do list started and ended.",
          result: Enum.join(["read " <> fingerprint | keys], "\n")
        },
        at
      )

  @doc "The `not-acknowledged` items of the Owner's list at `now` (`Conductor.Core.ToDoReads.owner_items/3`)."
  @spec owner_items(t(), DateTime.t() | nil) :: [map()]
  def owner_items(_to_do, nil), do: []
  def owner_items(to_do, now), do: ToDoReads.owner_items(to_do.reads, now, ack_within())

  defp ack_within, do: Application.fetch_env!(:conductor, :ack_within)
end
