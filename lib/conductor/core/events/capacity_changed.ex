defmodule Conductor.Core.Events.CapacityChanged do
  @moduledoc """
  The Event that the StateKeeper publishes when a read of the Capacity Sensor or of the CI Sensor changes the capacity
  items of the TechLead's to-do list (conductor#669; `Conductor.Core.Capacity.Crossings.put/2`). It goes to the
  subscribers only, such as the Progress page, which loads its lists again. No Command comes from it: only the TechLead
  ends a capacity signal, so no message goes to the Owner (conductor#782).

  - `shown`: the state of each signal that the list holds now, by its name.
  """

  @type t :: %__MODULE__{shown: %{String.t() => :warn | :over | :no_data}}

  @enforce_keys [:shown]
  defstruct [:shown]
end
