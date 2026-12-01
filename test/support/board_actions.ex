defmodule Conductor.BoardActions do
  @moduledoc """
  The Owner's actions on the board of the test GitHost (test/support/fake_git_host.ex), for the feature tests. An
  action moves a Card, then runs the board reconcile and each Command it picks, with the Engineer that config names.
  No action depends on the AI tool of the Engineer.
  """

  # Its own top-level boundary: only the feature tests call it.
  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [{Conductor, :compile}, Conductor.FakeGitHost, Conductor.Inputs],
    exports: []

  alias Conductor.FakeGitHost
  alias Conductor.Inputs.Sensors.Board

  @doc "Moves `card` into Build on the test GitHost, runs the board reconcile, and runs each Command it picks."
  def drag_into_build(card) do
    FakeGitHost.move(card, "Build")
    reconcile()
  end

  @doc "Runs the board reconcile, as one tick of the Poller does, and runs each Command it picks."
  def reconcile do
    :ok = Board.read_all()
    # ObanUniqueJob runs each Command it holds (Oban runs no queue in the tests: config/test.exs).
    Oban.drain_queue(queue: :default)
    :ok
  end
end
