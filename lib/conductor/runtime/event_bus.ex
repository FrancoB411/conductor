defmodule Conductor.Runtime.EventBus do
  @moduledoc """
  Delivers each Event of the StateKeeper (guides/architecture/loop-and-state.md, step 4): to the Displays that
  subscribe, through `Phoenix.PubSub`, and to the CommandPicker, whose Commands it hands to ObanUniqueJob. It hands
  the Commands of the API to ObanUniqueJob the same way (`hand/1`, conductor#97), so ObanUniqueJob has one caller.
  """

  alias Conductor.Core.CommandPicker
  alias Conductor.Core.Events.CardChanged
  alias Conductor.Runtime.ObanUniqueJob

  # The tests subscribe to it too (test/support/state_keeper_reads.ex).
  @topic "events"

  @doc "Delivers `event` to the subscribers, and hands the Commands the CommandPicker picks from it to ObanUniqueJob."
  @spec publish(CardChanged.t()) :: :ok
  def publish(%CardChanged{} = event) do
    :ok = Phoenix.PubSub.broadcast(Conductor.PubSub, @topic, {:event, event})
    Enum.each(CommandPicker.pick(event, merge?: merge?()), &ObanUniqueJob.enqueue/1)
  end

  @doc """
  Hands one Command of the API to ObanUniqueJob: `:ok` when ObanUniqueJob keeps it, `:dropped` when a job of the same
  Card, Command and fingerprint is kept already.
  """
  @spec hand(CommandPicker.command()) :: :ok | :dropped
  def hand(command), do: ObanUniqueJob.enqueue(command)

  # The Owner merges by hand: Conductor picks no merge unless config sets `:auto_merge` (config/config.exs). No
  # environment variable sets it, so production never merges, whatever BOARD_POLLER_ENABLED says.
  # shortcut: the merge is off until card 6b adds the CheckStep Reversible, which turns it on
  defp merge?, do: Application.get_env(:conductor, :auto_merge, false) == true
end
