defmodule Conductor.Runtime.EventBus do
  @moduledoc """
  Delivers each Event of the StateKeeper (guides/architecture/loop-and-state.md, step 4): to the Displays that
  subscribe, through `Phoenix.PubSub`, and to the CommandPicker, whose Commands it hands to ObanUniqueJob. An
  `InputArrived` Event (conductor#57), an `InputChanged` Event, a `ChecksRan` Event and an `EpicMet` Event (conductor#201) go to the CommandPicker only. The EventBus hands the Commands of the API to ObanUniqueJob the same way
  (`hand/1`, conductor#97), so ObanUniqueJob has one caller.

  A `StopChanged` Event goes to the subscribers, such as the Progress page (conductor#182), and to the CommandPicker,
  which picks the Command that alerts the Owner of a Delay (conductor#83).

  A `DependenciesChanged` Event goes to the CommandPicker. The first one since the start goes to the subscribers too, so
  the Progress page shows the milestones when they are known, with no reload (conductor#745). A later one makes no page
  load again.

  A `WorkEnded` Event goes to the subscribers and to the CommandPicker, which picks the Stop Command from it
  (conductor#58), keyed by the session that started after an earlier stop, so a second Engineer of the Card gets a stop
  too (conductor#741). For a Card that the Owner took off the Board, the EventBus first has ObanUniqueJob cancel the queued Commands of the Card, so no
  Command runs for a Card that the Owner removed.

  An `EngineerEnded` Event goes to the CommandPicker only, which picks the removal of the Card's `Building` label from
  it (conductor#202). The StateKeeper publishes it again at each pass (conductor#538), so no page reloads for it.

  A `CheckRanAgain` Event follows a `CardChanged` whose walk stops at a Check that the Owner or the TechLead asked to
  run again (conductor#204). It holds only the fix Command that the CommandPicker picks from that `CardChanged`, with
  the time of the request added to its fingerprint and named in the Command (`:again`). The EventBus hands that
  Command to ObanUniqueJob, which runs the fix once more. The CommandPicker stays as it is, so the laws of conductor#64
  and their proofs stay as they are.

  A `BuildQueue` Event goes to the subscribers and to the CommandPicker, which picks the start of the Engineer of each
  top waiting Card in Build while fewer Engineers than the limit run (`CommandPicker.admit/1`, conductor#203), each
  keyed by the session that it follows (`CommandPicker.after_end/2`, conductor#654). A
  `LimitChanged` Event, a move of the Engineer limit, goes to the subscribers only, such as the Controls page. A
  `MeasuresChanged` Event, a new today Fact of the Measures Sensor, goes to the subscribers only, such as the Progress
  page (conductor#582).

  A `CapacityChanged` Event goes to the subscribers, such as the Progress page, and to the CommandPicker, which picks one
  message to the Owner for each signal that crossed its budget (`CommandPicker.over_budget/1`, conductor#669).

  A `TechLeadMissing` Event goes to the CommandPicker only, which picks the start of the TechLead (conductor#291). A
  `ToDoChanged` Event goes to the CommandPicker only, which picks the typing of the TechLead's to-do list into its
  session (conductor#275).

  From a `CardChanged` it also hands on the update of a branch behind master, which the CommandPicker picks outside
  `pick/1` (`CommandPicker.update/1`, conductor#49).

  A `MovedBack` Event goes to the subscribers and to the CommandPicker, which picks the comment that tells the Reason of
  the move back on the Card (`CommandPicker.back/1`, conductor#59).

  Each Command goes to ObanUniqueJob with its Reason, which `Conductor.Core.Reasons` gives from the Event that picked it
  (conductor#59). The Reason of the fix that a `CheckRanAgain` Event holds names the request to run its Check again.
  ObanUniqueJob keys each fix Command by the hash of its name and input params (conductor#574).

  The CommandPicker may pick the merge. The Check `Reversible` holds an Irreversible Card for the Owner's merge, so
  only a Card whose merge the Owner's move into Build approved reaches the merge (conductor#84).
  """

  alias Conductor.Core.CommandPicker
  alias Conductor.Core.Events.CardChanged
  alias Conductor.Core.Events.DependenciesChanged
  alias Conductor.Core.Events.InputChanged
  alias Conductor.Core.Events.StopChanged
  alias Conductor.Core.Events.WorkEnded
  alias Conductor.Core.Reasons
  alias Conductor.Runtime.ObanUniqueJob

  # The tests subscribe to it too (test/support/state_keeper_reads.ex).
  @topic "events"

  @doc """
  Subscribes the caller to the Events that go to the subscribers: each arrives as `{:event, event}`. A Display, such as
  the Progress page (conductor#182), subscribes first and then loads its snapshot
  (guides/architecture/ui-and-operations.md, section 2).
  """
  @spec subscribe() :: :ok | {:error, term()}
  def subscribe, do: Phoenix.PubSub.subscribe(Conductor.PubSub, @topic)

  @doc "Delivers `event` to the subscribers, and hands the Commands the CommandPicker picks from it to ObanUniqueJob."
  @spec publish(
          CardChanged.t()
          | %{required(:waiting) => [binary()], optional(atom()) => term()}
          | %{required(:period) => binary(), optional(atom()) => term()}
          | InputChanged.t()
          | %{required(:detail) => binary(), optional(atom()) => term()}
          | DependenciesChanged.t()
          | WorkEnded.t()
          | %{required(:ended) => binary(), optional(atom()) => term()}
          | %{required(:epic) => binary(), optional(atom()) => term()}
          | %{required(:since) => binary(), optional(atom()) => term()}
          | StopChanged.t()
          | %{
              required(:fingerprint) => binary(),
              required(:count) => pos_integer(),
              optional(atom()) => term()
            }
          | %{required(:reason) => binary(), optional(atom()) => term()}
          | %{required(:checks) => [map()], optional(atom()) => term()}
          | %{required(:crossed) => [map()], optional(atom()) => term()}
          | %{required(:commands) => [CommandPicker.command()], optional(atom()) => term()}
        ) :: :ok
  def publish(%CardChanged{} = event) do
    :ok = Phoenix.PubSub.broadcast(Conductor.PubSub, @topic, {:event, event})

    (CommandPicker.pick(event) ++ CommandPicker.update(event))
    |> CommandPicker.with_card_text(event)
    |> hand_all(event)
  end

  # The BuildQueue Event, named by its field `waiting`, which no other Event has (conductor#203).
  def publish(%{waiting: _waiting} = event) do
    :ok = Phoenix.PubSub.broadcast(Conductor.PubSub, @topic, {:event, event})

    event
    |> CommandPicker.admit()
    |> CommandPicker.after_end(event)
    |> CommandPicker.with_card_text(event)
    |> hand_all(event)
  end

  # The LimitChanged Event (conductor#203) and the MeasuresChanged Event (conductor#582), named by their field `period`,
  # which no other Event has: they go to the subscribers only.
  def publish(%{period: _period} = event),
    do: Phoenix.PubSub.broadcast(Conductor.PubSub, @topic, {:event, event})

  # The ToDoChanged Event, named by its fields `fingerprint` and `count`, which no other Event has (conductor#275): it
  # goes to the CommandPicker only.
  def publish(%{fingerprint: _fingerprint, count: _count} = event),
    do: hand_all(CommandPicker.tell_tech_lead(event), event)

  # The CheckRanAgain Event, named by its field `commands`, which no other Event has (conductor#204): only its fix
  # goes on, with the time of the request in its fingerprint.
  def publish(%{again: _at, commands: commands}) do
    for command <- commands, do: ObanUniqueJob.enqueue(command, Reasons.again(command))
    :ok
  end

  # The ChecksRan Event, named by its field `checks`, which no other Event has (conductor#54): it goes to the
  # CommandPicker only.
  def publish(%{checks: _checks} = event),
    do: hand_all(CommandPicker.post(event), event)

  # The CapacityChanged Event, named by its field `crossed`, which no other Event has (conductor#669).
  def publish(%{crossed: _crossed} = event) do
    :ok = Phoenix.PubSub.broadcast(Conductor.PubSub, @topic, {:event, event})
    hand_all(CommandPicker.over_budget(event), event)
  end

  # The MovedBack Event, named by its fields `from`, `to` and `reason`, which no other Event has (conductor#59): it
  # posts the Reason of the move back as one comment.
  def publish(%{from: _from, to: _to, reason: _reason} = event) do
    :ok = Phoenix.PubSub.broadcast(Conductor.PubSub, @topic, {:event, event})
    hand_all(CommandPicker.back(event), event)
  end

  def publish(%InputChanged{} = event),
    do: hand_all(CommandPicker.report(event), event)

  # The InputArrived Event, named by its field `detail`, which no other Event has (conductor#57): it goes to the
  # CommandPicker only.
  def publish(%{detail: _detail} = event),
    do: hand_all(CommandPicker.notify(event), event)

  def publish(%DependenciesChanged{} = event) do
    if event.first?,
      do: :ok = Phoenix.PubSub.broadcast(Conductor.PubSub, @topic, {:event, event})

    hand_all(CommandPicker.redraw(event), event)
  end

  def publish(%StopChanged{} = event) do
    :ok = Phoenix.PubSub.broadcast(Conductor.PubSub, @topic, {:event, event})

    event
    |> CommandPicker.show()
    |> CommandPicker.with_card_text(event)
    |> hand_all(event)
  end

  # The cancel comes before the Stop Command, and spares it.
  def publish(%WorkEnded{card: card, why: why} = event) do
    :ok = Phoenix.PubSub.broadcast(Conductor.PubSub, @topic, {:event, event})
    if why == :off_board, do: ObanUniqueJob.cancel_queued(card)

    event
    |> CommandPicker.stop()
    |> CommandPicker.after_end(%{ends: ObanUniqueJob.started_again(card)})
    |> hand_all(event)
  end

  # The EpicMet Event, named by its field `epic`, which no other Event has (conductor#201): it goes to the
  # CommandPicker only.
  def publish(%{epic: _epic} = event),
    do: hand_all(CommandPicker.close(event), event)

  # The TechLeadMissing Event, named by its field `since`, which no other Event has (conductor#291): it goes to the
  # CommandPicker only.
  def publish(%{since: _since} = event),
    do: hand_all(CommandPicker.start_tech_lead(event), event)

  # The EngineerEnded Event, named by its field `ended`, which no other Event has (conductor#202): it goes to the
  # CommandPicker only, as the StateKeeper publishes it again at each pass (conductor#538).
  def publish(%{ended: _ended} = event),
    do: hand_all(CommandPicker.unlabel(event), event)

  @doc """
  Hands one Command of the API to ObanUniqueJob, with the Reason that `asked` gives (`Conductor.Core.Reasons.of/2`):
  the Role of the person who asked, or the start or end that the settings of an Account follow. `:ok` when
  ObanUniqueJob keeps it, `:dropped` when a job of the same Card, Command and fingerprint is kept already.
  """
  @spec hand(CommandPicker.command(), %{role: atom()} | %{event: binary()}) :: :ok | :dropped
  def hand(command, asked), do: ObanUniqueJob.enqueue(command, Reasons.of(command, asked))

  # Hands each of `commands` to ObanUniqueJob, with the Reason that `event`, the Event that picked it, gives.
  defp hand_all(commands, event) do
    for command <- commands, do: ObanUniqueJob.enqueue(command, Reasons.of(command, event))
    :ok
  end
end
