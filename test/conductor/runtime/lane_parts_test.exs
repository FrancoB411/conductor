defmodule Conductor.Runtime.LanePartsTest do
  @moduledoc """
  The parts of a Lane card that the StateKeeper adds to each lane for the Progress page (conductor#427,
  `Conductor.Runtime.StateKeeper.LaneParts`): the pill, the total time, the ETA, the summary and the pull request.
  """

  use ExUnit.Case, async: true

  alias Conductor.Core.Facts.Card
  alias Conductor.Core.Facts.PullRequest
  alias Conductor.Runtime.StateKeeper.LaneParts

  # Mon 2026-12-07, 10:00 AM EST.
  @now ~U[2026-12-07 15:00:00Z]

  test "a working Card has the Working pill, no ETA, and no summary or pull request before its Facts name them" do
    lane = lane(nil, -300)

    assert %{pill: {"Working", :moving}, total: 300, eta: nil, summary: nil, pr: nil} =
             LaneParts.add(lane, nil, %{}, @now)
  end

  test "an open Stop with a budget has the ETA at which it spends that budget, in the Owner's zone" do
    lane = lane("ci-running", -60)
    first = %{began_at: DateTime.add(@now, -3600)}
    body = "### Now We Can\nThe Owner sees the graph.\n\n### Why It Matters\nA."

    facts = %{
      card: %Card{card: "conductor#7", body: body},
      pull_request: %PullRequest{card: "conductor#7", number: 12}
    }

    parts = LaneParts.add(lane, [first, %{began_at: lane.since}], facts, @now)

    assert %{pill: {"CI", :machine}, total: 3600, summary: "The Owner sees the graph.", pr: 12} =
             parts

    assert parts.eta =~ ~r/^\d{1,2}:\d{2} (AM|PM)$/
  end

  test "an open Stop of a Cause with no budget has no ETA" do
    assert %{eta: nil, pill: {"Ended", :not_running}} =
             LaneParts.add(lane("session-not-ended", -60), nil, %{}, @now)
  end

  defp lane(cause, seconds),
    do: %{card: "conductor#7", cause: cause, since: DateTime.add(@now, seconds)}
end
