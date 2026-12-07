defmodule Mix.Tasks.Conductor.Status do
  @shortdoc "Names the copy of Conductor that works, its port and its commit"
  @moduledoc """
  The status command (conductor#132): one line that names the copy that holds the lock, its port and its commit, and
  the front door, the fixed address that leads to it.

      mix conductor.status

  `make status` runs it in the devShell of the copy. It prints

      status: Blue works on port 4011 at commit <sha>; the front door is port 4010

  or `status: no copy holds the lock` when no copy of Conductor works.
  """
  use Mix.Task
  use Conductor.Boundaries.Declare, classify_to: Conductor.Runtime.Deploy

  alias Conductor.Runtime.Deploy.Copy

  # The config only: this command must never start Conductor itself, or a second Poller would run.
  @requirements ["app.config"]

  @impl true
  def run(_args), do: Mix.shell().info("status: " <> line(Copy.holder()))

  defp line(:none), do: "no copy holds the lock"

  defp line({:ok, %{copy: copy, commit: commit}}),
    do:
      "#{String.capitalize(copy)} works on port #{Copy.port(copy)} at commit #{commit}" <>
        front_door(Copy.config(:front_door))

  defp front_door(nil), do: ""
  defp front_door(port), do: "; the front door is port #{port}"
end
