defmodule Conductor.Inputs.PollerPass do
  @moduledoc """
  The job of the Poller (guides/architecture/loop-and-state.md, section 6): the board reconcile, then the read of each
  Engineer's state line, then the dependencies of the open Cards when the config names a roadmap repo (conductor#73),
  then the time (conductor#53). The StateKeeper records the Stops at that time, from the Facts of
  the same pass. A Gitea error stops the pass, as it stops the board reconcile; the next tick reads all again.
  """

  alias Conductor.Inputs.Sensors.Board
  alias Conductor.Inputs.Sensors.Clock
  alias Conductor.Inputs.Sensors.Engineers
  alias Conductor.Inputs.Sensors.GitHost

  @doc "Runs one Poller pass."
  @spec run() :: :ok
  def run do
    :ok = Board.read_all()
    :ok = Engineers.read_all()
    if Application.get_env(:conductor, :roadmap), do: :ok = GitHost.read_dependencies()
    Clock.read()
  end
end
