defmodule Conductor.Core.Events.CapacityChanged do
  @moduledoc """
  The Event that the StateKeeper publishes when a read of the Capacity Sensor changes a to-do list, or when a signal
  crosses its budget (conductor#669; `Conductor.Core.Capacity.Crossings.put/3`). It goes to the subscribers, such as the Progress
  page, which loads its lists again, and to the CommandPicker, which picks one message to the Owner for each signal of
  `crossed`.

  - `crossed`: each signal that passed its budget since the Owner last heard of it: its name, the text of the message,
    and the time of the sample that showed it, in Unix seconds. Empty when only a warning came or went.
  """

  @type crossing :: %{signal: String.t(), text: String.t(), at: integer()}
  @type t :: %__MODULE__{crossed: [crossing()]}

  @enforce_keys [:crossed]
  defstruct [:crossed]
end
