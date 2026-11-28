defmodule Conductor.Check.OnlyClockReadsTime do
  @moduledoc """
  Fails the build at each read of the system clock in `lib/` outside the Clock Sensor
  (`Conductor.Inputs.Sensors.Clock`; guides/architecture/boundary.md, rule 8). Every other module gets the time from
  the Clock. Aliases are resolved, so `alias DateTime, as: D` and `D.utc_now()` fail too. The issue names the module,
  the call and its line.
  """

  use Credo.Check,
    base_priority: :high,
    category: :warning,
    explanations: [
      check: """
      Only the Clock Sensor reads the system clock. Every other module gets the time from the Clock
      (guides/architecture/boundary.md, rule 8).
      """
    ]

  alias Conductor.Check.Calls

  @clock "Conductor.Inputs.Sensors.Clock"

  @reads ~w(DateTime.utc_now DateTime.now System.os_time System.system_time Date.utc_today NaiveDateTime.utc_now
            NaiveDateTime.local_now Time.utc_now :os.system_time :erlang.system_time :calendar.universal_time)

  @impl true
  def run(%Credo.SourceFile{filename: "lib/" <> _} = source_file, params),
    do: Calls.issues(__MODULE__, source_file, params, &message/1)

  def run(_source_file, _params), do: []

  defp message(%{module: module, call: call}) do
    if call in @reads and not clock?(module),
      do: "#{module || "A module"} reads the system clock with #{call}; get the time from the Clock."
  end

  defp clock?(nil), do: false
  defp clock?(module), do: module == @clock or String.starts_with?(module, @clock <> ".")
end
