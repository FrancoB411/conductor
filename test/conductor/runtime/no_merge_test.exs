defmodule Conductor.Runtime.NoMergeTest do
  @moduledoc """
  The Owner merges by hand until card 6b (conductor#20): the board reconcile and the Commands it picks never merge a
  green pull request.
  """

  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes, and ObanUniqueJob writes to
  # the shared sandbox.
  use ExUnit.Case, async: false

  alias Conductor.FakeGitHost
  alias Conductor.Inputs.Sensors.Board

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    start_supervised!(FakeGitHost)
    start_supervised!(Conductor.FakeEngineer)
    :ok
  end

  test "a green pull request of a Card in Review is not merged" do
    card = "conductor##{System.unique_integer([:positive])}"
    FakeGitHost.add_card(card)
    FakeGitHost.move(card, "Review")
    FakeGitHost.open_pull_request(card, "c0ffee1")
    FakeGitHost.ci_passed(card)

    :ok = Board.read_all()
    Oban.drain_queue(queue: :default)

    assert FakeGitHost.merges(card) == 0
    assert FakeGitHost.column(card) == {:ok, "Review"}
  end
end
