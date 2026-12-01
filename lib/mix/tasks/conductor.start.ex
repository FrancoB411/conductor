defmodule Mix.Tasks.Conductor.Start do
  @shortdoc "Starts or restarts Conductor in the tmux session conductor"
  @moduledoc """
  The start of Conductor (conductor#43, ADR 0018): `Conductor.Start.run/1`. It takes no arguments: the run copy, the
  port and the Engineer folder come from the env vars that `scripts/start.sh` gives it.

      mix conductor.start

  `make start` runs it in the run copy, `~/conductor-run`, inside the devShell of the run copy's `flake.lock`. Mix
  compiles the run copy first, so a run copy that does not compile stops the start before any `tmux` call. It exits 1
  with one line `start: <reason>` when the start fails.
  """
  use Mix.Task
  use Conductor.Boundaries.Declare, classify_to: Conductor

  # The config only: this command must never start Conductor itself, or a second Poller would run.
  @requirements ["app.config"]

  @impl true
  # A test of this line would start Conductor; the scenarios of conductor#43 run Conductor.Start.run/1 with options.
  # coveralls-ignore-next-line
  def run([]), do: with({:error, _} <- Conductor.Start.run([]), do: exit({:shutdown, 1}))
  def run(_args), do: Mix.raise("usage: mix conductor.start (it takes no arguments)")
end
