defmodule Conductor.Runtime.StateKeeper.ToDoRecorder do
  @moduledoc """
  The helper of `StateKeeper.StopRecorder` that follows the TechLead's to-do list in the TechLead's session
  (conductor#275), with the pure rules of `Conductor.Core.ToDoReads`. Only the StopRecorder calls it.

  - `to_do/4` and `put_read/2`: the to-do list of a Role (`Conductor.Core.ToDo`), from the open Stops and the reads of
    each pull Sensor.
  - At each Clock Fact (`clock/3`) it reads the TechLead's list (`to_do/4`), and gives the
    `ToDoChanged` Event of a list to type, and one `StopChanged` Event (`:not_acknowledged`) for each Wait that the
    TechLead did not read `ack_within` seconds after it joined the TechLead's list. Its comment is the Delay comment of
    the Cause `not-acknowledged` (`Conductor.Core.Stops.alert/1`). At its first Clock Fact it reads back the last list
    that the TechLead read from the Action log (`Conductor.Core.ToDoReads.restore/2`), so a restart does not ask the
    TechLead again, nor alert the Owner, for a list that the TechLead read.
  - At each run of `tell_tech_lead` that the Action log gets (`typed/3`) it marks the list as typed, when the run ended
    `done`.
  - At each `Engineers` Fact (`line/3`) it reads the TechLead's state line, and writes each list that the TechLead read
    into the Action log of the key `tech-lead` (`StateKeeper.ActionTable`), with its fingerprint and the time of the
    `Stop` of its turn.
  - It gives the `not-acknowledged` items of the Owner's list (`owner_items/2`).

  `ack_within` is the setting `config :conductor, :ack_within`, in seconds: 600 in config/config.exs.
  """

  alias Conductor.Core.Events.StopChanged
  alias Conductor.Core.Events.ToDoChanged
  alias Conductor.Core.Stops
  alias Conductor.Core.ToDo
  alias Conductor.Core.ToDoReads
  alias Conductor.Runtime.StateKeeper.ActionTable
  alias Conductor.Runtime.StateKeeper.StopTable

  # The key of the TechLead's entries in the Action log, as the TechLead's Commands name it.
  @key "tech-lead"

  @typedoc "An Event of the TechLead's list at a Clock Fact."
  @type event :: ToDoChanged.t() | StopChanged.t()

  @typedoc """
  What the helper keeps: the rules' value, the TechLead's newest state line, and whether it read back the last list
  read.
  """
  @type t :: %{reads: ToDoReads.t(), line: ToDoReads.line(), restored: boolean()}

  @typedoc "The Role of a to-do list."
  @type role :: ToDo.role()

  @typedoc "One item of a to-do list."
  @type item :: ToDo.item() | ToDo.deploy_item() | ToDo.sensor_item()

  @typedoc "The last result and the failed reads in a row of each pull Sensor, for the Owner's list (conductor#205)."
  @type sensor_reads :: ToDo.sensor_reads()

  @doc "Puts the result of one read of a pull Sensor into `reads` (`Conductor.Core.ToDo.put_read/2`, conductor#205)."
  @spec put_read(sensor_reads(), %{sensor: atom(), result: atom()}) :: sensor_reads()
  defdelegate put_read(reads, read), to: ToDo

  @doc """
  The to-do list of `role` (`Conductor.Core.ToDo`): the unreachable Sensors of `sensors` (conductor#205) and the last
  failed Deploy `deploy_failed` (conductor#213) first, then the open Stops at `now`, the time of the last Clock Fact; no
  Stop before the first one. `:error` when the read fails.
  """
  @spec to_do(DateTime.t() | nil, map() | nil, sensor_reads(), role()) ::
          {:ok, [item()]} | :error
  def to_do(now, deploy_failed, sensors, role) do
    with {:ok, items} <- stop_items(now, role),
         do: {:ok, ToDo.sensors(sensors, role) ++ ToDo.deploy(deploy_failed, role) ++ items}
  end

  defp stop_items(nil, _role), do: {:ok, []}

  defp stop_items(now, role) do
    with {:ok, open} <- StopTable.open(),
         do: {:ok, ToDo.for_role(for({_card, stop} <- open, do: stop), role, now)}
  end

  @doc "What the helper keeps before its first Fact."
  @spec new() :: t()
  def new, do: %{reads: ToDoReads.new(), line: nil, restored: false}

  @doc """
  At a Clock Fact at `now`, with `stops` what the StopRecorder keeps: the new value, and the Events of the TechLead's
  list. A read of the list that fails changes nothing, and the next Clock Fact tries again.
  """
  @spec clock(t(), map(), DateTime.t()) :: {t(), [event()]}
  def clock(to_do, stops, now) do
    to_do = restore(to_do)

    case to_do(now, stops.deploy_failed, stops.sensors, :tech_lead) do
      {:ok, items} ->
        {reads, changed, late} =
          ToDoReads.clock(to_do.reads, items, to_do.line, {now, ack_within()})

        {%{to_do | reads: reads},
         changed ++ for({item, at} <- late, item.card, do: alert(item, at))}

      :error ->
        {to_do, []}
    end
  end

  # The last list that the TechLead read, from the Action log, once. A read that fails tries again at the next Clock
  # Fact.
  defp restore(%{restored: true} = to_do), do: to_do

  defp restore(to_do) do
    case ActionTable.of_card(@key) do
      {:ok, actions} ->
        %{to_do | reads: ToDoReads.restore(to_do.reads, last_read(actions)), restored: true}

      :error ->
        to_do
    end
  end

  defp last_read(actions) do
    Enum.reduce(actions, nil, fn
      %{command: "read_to_do", result: "read " <> fingerprint}, _last -> fingerprint
      _action, last -> last
    end)
  end

  # The alert of a Wait that the TechLead did not see: the Delay comment of `not-acknowledged`, since it joined the
  # TechLead's list.
  defp alert(item, joined_at),
    do: %StopChanged{
      card: item.card,
      stop: item.stop,
      change: :not_acknowledged,
      comment: Stops.alert(%{cause: "not-acknowledged", began_at: joined_at})
    }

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
  defp log_read(%{fingerprint: fingerprint, at: at}),
    do:
      ActionTable.write(
        %{
          card: @key,
          command: "read_to_do",
          reason: "The TechLead's turn of its to-do list started and ended.",
          result: "read " <> fingerprint
        },
        at
      )

  @doc "The `not-acknowledged` items of the Owner's list at `now` (`Conductor.Core.ToDoReads.owner_items/3`)."
  @spec owner_items(t(), DateTime.t() | nil) :: [map()]
  def owner_items(_to_do, nil), do: []
  def owner_items(to_do, now), do: ToDoReads.owner_items(to_do.reads, now, ack_within())

  defp ack_within, do: Application.fetch_env!(:conductor, :ack_within)
end
