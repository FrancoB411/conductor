defmodule Conductor.Check.OnlyClockUpdatesTime do
  @moduledoc """
  Fails the build at each place in `lib/` outside the Clock Sensor (`Conductor.Inputs.Sensors.Clock`) that sets the
  StateKeeper's time (guides/architecture/boundary.md, rule 8): a call of `StateKeeper.update_time/1`, and a `Clock`
  Fact built by hand, which `StateKeeper.update/1` would take as the time too. Aliases are resolved. The issue names
  the module, the call and its line.
  """

  use Credo.Check,
    base_priority: :high,
    category: :warning,
    explanations: [
      check: """
      Only the Clock Sensor sets the StateKeeper's time, with `StateKeeper.update_time/1`. Every other module gets the
      time from the Clock (guides/architecture/boundary.md, rule 8).
      """
    ]

  alias Conductor.Check.Calls

  @clock "Conductor.Inputs.Sensors.Clock"
  @update_time "Conductor.Runtime.StateKeeper.update_time"
  @fact "%Conductor.Core.Facts.Clock"

  @impl true
  def run(%Credo.SourceFile{filename: "lib/" <> _} = source_file, params),
    do: Calls.issues(__MODULE__, source_file, params, &message/1)

  def run(_source_file, _params), do: []

  defp message(%{module: module, call: @update_time}) do
    if not clock?(module),
      do: "#{module || "A module"} sets the StateKeeper's time with StateKeeper.update_time/1; only the Clock sets it."
  end

  defp message(%{module: module, call: @fact}) do
    if not clock?(module),
      do: "#{module || "A module"} builds a Clock Fact, which sets the StateKeeper's time; only the Clock sets it."
  end

  defp message(_found), do: nil

  defp clock?(nil), do: false
  defp clock?(module), do: module == @clock or String.starts_with?(module, @clock <> ".")
end
