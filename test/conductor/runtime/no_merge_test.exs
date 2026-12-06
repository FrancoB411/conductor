defmodule Conductor.Runtime.NoMergeTest do
  @moduledoc """
  The Owner merges an Irreversible Card (conductor#84): the board reconcile and the Commands it picks never merge the
  green pull request of a Card with the Irreversible label.
  """

  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes, and ObanUniqueJob writes to
  # the shared sandbox.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Inputs.Sensors.Board

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    start_supervised!(Fake)
    start_supervised!(Conductor.FakeAISession)
    :ok
  end

  test "a green pull request of an Irreversible Card in Review is not merged" do
    card = "conductor##{System.unique_integer([:positive])}"
    Fake.add_card(card)
    Fake.add_label(card, "change/irreversible")
    Fake.move(card, "Review")
    Fake.open_pull_request(card, "c0ffee1")
    Fake.ci_passed(card)

    :ok = Board.read_all()
    Oban.drain_queue(queue: :default)

    assert Fake.merges(card) == 0
    assert Fake.column(card) == {:ok, "Review"}
  end
end
