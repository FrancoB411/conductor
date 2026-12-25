defmodule Conductor.Core.Facts.CapacityRead do
  @moduledoc """
  A Fact that the Capacity Sensor reads every 10 minutes (conductor#669): each capacity signal of the machines, from
  the store of the machine metrics. It is a Fact of no one Card. The StateKeeper compares each signal with its budget
  (`Conductor.Core.Capacity`), and keeps no sample.

  - `signals`: each signal with its name (`id`), such as `server memory`, its `kind`, the key of its budget, and its
    `samples` of the last 24 hours, each `{Unix seconds, value}`, the oldest first, at least one.
  - `missing`: the name of each signal that each machine should have and that the store does not hold, such as the load of
    a machine that sends no count of its CPU threads. Such a signal must not look healthy.
  """

  @type t :: %__MODULE__{signals: [Conductor.Core.Capacity.signal()], missing: [String.t()]}

  @enforce_keys [:signals]
  defstruct [:signals, missing: []]
end
