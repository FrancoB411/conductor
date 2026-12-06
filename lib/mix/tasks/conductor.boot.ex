defmodule Mix.Tasks.Conductor.Boot do
  @shortdoc "Turns the start of Conductor at boot off or on"
  @moduledoc """
  The opt-out of the start at boot (conductor#293): `Conductor.Start.Boot.off/2` and `on/2`, for the user of HOME.

      mix conductor.boot off
      mix conductor.boot on

  `make boot-off` and `make boot-on` run it in the devShell of the copy. `off` writes the marker `~/conductor/boot-off`
  and removes the unit, so `make start` installs it no more; `on` deletes the marker and installs the unit again.
  """
  use Mix.Task
  use Conductor.Boundaries.Declare, classify_to: Conductor

  alias Conductor.Start.Boot

  # The config only: this command must never start Conductor itself, or a second Poller would run.
  @requirements ["app.config"]

  @impl true
  # A test of these clauses would change the systemd of the machine; the scenarios of conductor#293 run Boot.off/2 and
  # Boot.on/2 with stand-ins.
  # coveralls-ignore-start
  def run(["off"]), do: say(Boot.off(System.get_env(), Boot.tools()))
  def run(["on"]), do: say(Boot.on(System.get_env(), Boot.tools()))
  def run(_args), do: Mix.raise("usage: mix conductor.boot off|on")

  defp say(lines), do: Enum.each(lines, &Mix.shell().info("boot: " <> &1))
  # coveralls-ignore-stop
end
