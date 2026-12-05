defmodule Conductor.Runtime.EventBus do
  @moduledoc """
  Delivers each Event of the StateKeeper (guides/architecture/loop-and-state.md, step 4): to the Displays that
  subscribe, through `Phoenix.PubSub`, and to the CommandPicker, whose Commands it hands to ObanUniqueJob. An
  `InputChanged` Event, a `ChecksRan` Event and a `DependenciesChanged` Event go to the CommandPicker only. The EventBus hands the Commands of the API to ObanUniqueJob the same way
  (`hand/1`, conductor#97), so ObanUniqueJob has one caller.

  A `StopChanged` Event goes to the subscribers and to the CommandPicker, which picks the Command that shows the Card's
  state or alerts the Owner of a Delay (conductor#83).

  A `WorkEnded` Event goes to the subscribers and to the CommandPicker, which picks the Stop Command from it (conductor#58). For a Card
  that the Owner took off the Board, the EventBus first has ObanUniqueJob cancel the queued Commands of the Card, so no
  Command runs for a Card that the Owner removed.

  An `EngineerEnded` Event goes to the subscribers and to the CommandPicker, which picks the removal of the Card's
  `Building` label from it (conductor#202).

  A `CheckRanAgain` Event follows a `CardChanged` whose walk stops at a Check that the Owner or the TechLead asked to
  run again (conductor#204). The EventBus hands only the fix Command that the CommandPicker picks from that
  `CardChanged`, with the time of the request added to its fingerprint and named in the Command (`:again`), so
  ObanUniqueJob runs the fix once more. The CommandPicker stays as it is, so the laws of conductor#64 and their proofs
  stay as they are.

  The CommandPicker may pick the merge. The Check `Reversible` holds an Irreversible Card for the Owner's merge, so
  only a Card whose merge the Owner's move into Build approved reaches the merge (conductor#84).
  """

  alias Conductor.Core.CommandPicker
  alias Conductor.Core.Events.CardChanged
  alias Conductor.Core.Events.DependenciesChanged
  alias Conductor.Core.Events.InputChanged
  alias Conductor.Core.Events.StopChanged
  alias Conductor.Core.Events.WorkEnded
  alias Conductor.Runtime.ObanUniqueJob

  # The tests subscribe to it too (test/support/state_keeper_reads.ex).
  @topic "events"

  @doc "Delivers `event` to the subscribers, and hands the Commands the CommandPicker picks from it to ObanUniqueJob."
  @spec publish(
          CardChanged.t()
          | InputChanged.t()
          | DependenciesChanged.t()
          | WorkEnded.t()
          | %{required(:ended) => binary(), optional(atom()) => term()}
          | StopChanged.t()
          | %{required(:checks) => [map()], optional(atom()) => term()}
          | %{required(:changed) => CardChanged.t(), optional(atom()) => term()}
        ) :: :ok
  def publish(%CardChanged{} = event) do
    :ok = Phoenix.PubSub.broadcast(Conductor.PubSub, @topic, {:event, event})

    Enum.each(CommandPicker.pick(event, merge?: true), &ObanUniqueJob.enqueue/1)
  end

  # The CheckRanAgain Event, named by its field `changed`, which no other Event has (conductor#204): it goes to the
  # CommandPicker only, and only the fix goes on.
  def publish(%{changed: %CardChanged{fix: fix} = changed, again: at}) do
    for %{command: ^fix, fingerprint: fingerprint} = command <-
          CommandPicker.pick(changed, merge?: true),
        do:
          ObanUniqueJob.enqueue(
            put_in(%{command | fingerprint: fingerprint <> ":again-" <> at}, [:again], at)
          )

    :ok
  end

  # The ChecksRan Event, named by its field `checks`, which no other Event has (conductor#54): it goes to the
  # CommandPicker only.
  def publish(%{checks: _checks} = event),
    do: Enum.each(CommandPicker.post(event), &ObanUniqueJob.enqueue/1)

  def publish(%InputChanged{} = event),
    do: Enum.each(CommandPicker.report(event), &ObanUniqueJob.enqueue/1)

  def publish(%DependenciesChanged{} = event),
    do: Enum.each(CommandPicker.redraw(event), &ObanUniqueJob.enqueue/1)

  def publish(%StopChanged{} = event) do
    :ok = Phoenix.PubSub.broadcast(Conductor.PubSub, @topic, {:event, event})
    Enum.each(CommandPicker.show(event), &ObanUniqueJob.enqueue/1)
  end

  # The cancel comes before the Stop Command, and spares it.
  def publish(%WorkEnded{card: card, why: why} = event) do
    :ok = Phoenix.PubSub.broadcast(Conductor.PubSub, @topic, {:event, event})
    if why == :off_board, do: ObanUniqueJob.cancel_queued(card)
    Enum.each(CommandPicker.stop(event), &ObanUniqueJob.enqueue/1)
  end

  # The EngineerEnded Event, named by its field `ended`, which no other Event has (conductor#202).
  def publish(%{ended: _ended} = event) do
    :ok = Phoenix.PubSub.broadcast(Conductor.PubSub, @topic, {:event, event})
    Enum.each(CommandPicker.unlabel(event), &ObanUniqueJob.enqueue/1)
  end

  @doc """
  Hands one Command of the API to ObanUniqueJob: `:ok` when ObanUniqueJob keeps it, `:dropped` when a job of the same
  Card, Command and fingerprint is kept already.
  """
  @spec hand(CommandPicker.command()) :: :ok | :dropped
  def hand(command), do: ObanUniqueJob.enqueue(command)
end
