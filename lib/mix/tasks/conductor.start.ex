defmodule Mix.Tasks.Conductor.Start do
  @shortdoc "Starts or restarts Conductor in the tmux session conductor"
  @moduledoc """
  The start of Conductor (conductor#43, ADR 0018): `Conductor.Start.run/1`. It takes no arguments: the run copy, the
  port and the Engineer folder come from the env vars that `scripts/start.sh` gives it.

      mix conductor.start

  `make start` runs it in the run copy, `~/conductor/blue`, inside the devShell of the run copy's `flake.lock`. Mix
  compiles the run copy first, so a run copy that does not compile stops the start before any `tmux` call. It exits 1
  with one line `start: <reason>` when the start fails. It gives the start the install of the unit that starts Conductor
  at boot (`Conductor.Start.Boot`, conductor#215), and the browser step that opens the start page
  (`Conductor.Start.Browser`, conductor#363).
  """
  use Mix.Task
  use Conductor.Boundaries.Declare, classify_to: Conductor

  alias Conductor.Start.Boot
  alias Conductor.Start.Browser

  # The config only: this command must never start Conductor itself, or a second Poller would run.
  @requirements ["app.config"]

  @impl true
  # A test of this function would start Conductor and change the systemd of the machine; the scenarios of conductor#43
  # and conductor#215 run Conductor.Start.run/1 with options.
  # coveralls-ignore-start
  def run([]) do
    tools = Boot.tools()

    with {:error, _} <-
           Conductor.Start.run(
             boot: &Boot.at_start(&1, tools),
             browser: &Browser.open(&1, Browser.tools())
           ),
         do: exit({:shutdown, 1})
  end

  # coveralls-ignore-stop
  def run(_args), do: Mix.raise("usage: mix conductor.start (it takes no arguments)")
end
