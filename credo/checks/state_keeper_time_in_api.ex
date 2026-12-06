defmodule Conductor.Check.StateKeeperTimeInAPI do
  @moduledoc """
  Fails the build at each call of `Clock.now/0` (`Conductor.Inputs.Sensors.Clock`) in the API, `lib/conductor/inputs/api/`
  (conductor#126). The API reads the time of the last `Clock` Fact from the StateKeeper, with `StateKeeper.now/0`, so
  each request and each Fact of a session read one time (guides/architecture/loop-and-state.md). Aliases are resolved.
  The issue names the module, the call and its line.
  """

  use Credo.Check,
    base_priority: :high,
    category: :warning,
    explanations: [
      check: """
      The API reads the time from the StateKeeper, with `StateKeeper.now/0`, not from the Clock: the time of the last
      `Clock` Fact (guides/architecture/loop-and-state.md).
      """
    ]

  alias Conductor.Check.Calls

  @now "Conductor.Inputs.Sensors.Clock.now"

  @impl true
  def run(%Credo.SourceFile{filename: "lib/conductor/inputs/api/" <> _} = source_file, params),
    do: Calls.issues(__MODULE__, source_file, params, &message/1)

  def run(_source_file, _params), do: []

  defp message(%{module: module, call: @now}),
    do: "#{module || "A module"} reads the time with Clock.now/0; the API reads it with StateKeeper.now/0."

  defp message(_found), do: nil
end
