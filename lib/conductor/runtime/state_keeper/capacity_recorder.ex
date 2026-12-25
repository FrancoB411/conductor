defmodule Conductor.Runtime.StateKeeper.CapacityRecorder do
  @moduledoc """
  The helper of `StateKeeper.ToDoView` that keeps the state of each capacity signal from the newest `CapacityRead`
  Fact (conductor#669), with the rules of `Conductor.Core.Capacity.Crossings`. Only the ToDoView calls it.

  It keeps no sample and writes no table. For a signal past its budget that it does not know, as after a restart, it
  reads from the Action log when the newest message to the Owner about the signal ran: the row of `report_delay` whose
  key is the name of the signal. So a Deploy sends the Owner no second message for one crossing. The StateKeeper deletes
  such a row after 30 days.

  **Bound:** in memory, one entry for each signal of the newest read.
  """

  alias Conductor.Core.Capacity
  alias Conductor.Core.Capacity.Crossings
  alias Conductor.Runtime.StateKeeper.ActionTable

  @typedoc "What it keeps of each signal, by its name."
  @type t :: Crossings.kept()

  @doc "What to keep after `fact`, a `CapacityRead` Fact, and the Event of the read, for the StateKeeper to publish."
  @spec put(t(), %{required(:signals) => [Capacity.signal()]}) :: {t(), [struct()]}
  def put(kept, %{signals: signals}) do
    told = for id <- Crossings.untold(kept, signals), into: %{}, do: {id, told(id)}
    Crossings.put(kept, signals, told)
  end

  # The time of the newest message to the Owner about the signal `id`: nil for none, `:unknown` when the read fails.
  defp told(id) do
    case ActionTable.of_card(id) do
      {:ok, actions} ->
        for(%{command: "report_delay", at: at} <- actions, do: DateTime.to_unix(at))
        |> List.last()

      :error ->
        :unknown
    end
  end
end
