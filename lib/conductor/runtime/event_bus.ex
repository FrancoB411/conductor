defmodule Conductor.Runtime.EventBus do
  @moduledoc """
  Delivers each Event of the StateKeeper (guides/architecture/loop-and-state.md, step 4): to the Displays that
  subscribe, through `Phoenix.PubSub`, and to the CommandPicker, whose Commands it hands to ObanUniqueJob. An
  `InputChanged` Event goes to the CommandPicker only.

  The CommandPicker may pick the merge. The CheckStep `Reversible` holds an Irreversible Card for the Owner's merge, so
  only a Card whose merge the Owner's move into Build approved reaches the merge (conductor#84).
  """

  alias Conductor.Core.CommandPicker
  alias Conductor.Core.Events.CardChanged
  alias Conductor.Core.Events.InputChanged
  alias Conductor.Runtime.ObanUniqueJob

  # The tests subscribe to it too (test/support/state_keeper_reads.ex).
  @topic "events"

  @doc "Delivers `event` to the subscribers, and hands the Commands the CommandPicker picks from it to ObanUniqueJob."
  @spec publish(CardChanged.t() | InputChanged.t()) :: :ok
  def publish(%CardChanged{} = event) do
    :ok = Phoenix.PubSub.broadcast(Conductor.PubSub, @topic, {:event, event})
    Enum.each(CommandPicker.pick(event, merge?: true), &ObanUniqueJob.enqueue/1)
  end

  def publish(%InputChanged{} = event),
    do: Enum.each(CommandPicker.report(event), &ObanUniqueJob.enqueue/1)
end
