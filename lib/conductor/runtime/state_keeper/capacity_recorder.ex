defmodule Conductor.Runtime.StateKeeper.CapacityRecorder do
  @moduledoc """
  The helper of `StateKeeper.ToDoView` that keeps the state of each capacity signal from the newest `CapacityRead`
  Fact (conductor#669), with the rules of `Conductor.Core.Capacity.Crossings`. Only the ToDoView calls it.

  It keeps no sample. The Action log holds, under the name of the signal, what must outlive a restart:

  - The row `report_delay` of each message to the Owner, which ObanUniqueJob writes.
  - The row `capacity_fell_back` of the end of a message: the signal fell back under 90% of its budget. This helper writes
    it once. When the write fails, the next read tries again.

  For a signal that it does not know, as after a restart, the newest of these rows tells whether a message still counts.
  So a Deploy sends no second message for one crossing, and a new crossing sends its message, however long ago the signal
  fell back. The StateKeeper deletes each row after 30 days, so a signal that stays past its budget for longer sends one
  more message after a restart.

  **Bound:** in memory, one entry for each signal of the newest read. In the Action log, at most one
  `capacity_fell_back` row for each message.
  """

  alias Conductor.Core.Capacity.Crossings
  alias Conductor.Runtime.StateKeeper.ActionTable

  # The command of the row of a fall back, and the two rows that tell whether a message counts.
  @fell_back "capacity_fell_back"
  @rows ["report_delay", @fell_back]

  @typedoc "What it keeps of each signal, by its name."
  @type t :: Crossings.kept()

  @doc "What to keep after `fact`, a `CapacityRead` Fact, and the Event of the read, for the StateKeeper to publish."
  @spec put(t(), Crossings.read()) :: {t(), [struct()]}
  def put(kept, fact) do
    told = for id <- Crossings.untold(kept, fact.signals), into: %{}, do: {id, told(id)}
    {new, events} = Crossings.put(kept, fact, told)

    {Enum.reduce(Crossings.ended(kept, fact.signals, told), new, &log_end/2), events}
  end

  # Writes the end of the message about the signal `id`. After a failed write the next read asks the Action log again,
  # finds the old message, and writes its end. A new message ends the old one by itself.
  defp log_end({id, at}, kept) do
    entry = %{
      card: id,
      command: @fell_back,
      reason: "The capacity signal #{id} fell back under 90% of its budget.",
      result: "done"
    }

    case {ActionTable.write(entry, DateTime.from_unix!(at)), kept[id]} do
      {:error, %{told: nil} = signal} -> %{kept | id => %{signal | told: :unknown}}
      _written_or_told_again -> kept
    end
  end

  # The time of the message to the Owner about the signal `id` that still counts: nil for none, `:unknown` when the read
  # fails.
  defp told(id) do
    case ActionTable.of_card(id) do
      {:ok, actions} -> actions |> Enum.filter(&(&1.command in @rows)) |> List.last() |> told_at()
      :error -> :unknown
    end
  end

  defp told_at(%{command: "report_delay", at: at}), do: DateTime.to_unix(at)
  defp told_at(_fell_back_or_none), do: nil
end
