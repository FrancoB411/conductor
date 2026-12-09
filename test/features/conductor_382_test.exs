defmodule Conductor.Features.Conductor382Test do
  # dendral/conductor#382: a closed Card with no Engineer session gets no new Stop, in any column. conductor#224 was
  # closed in Build, SpecValid held it in Draft, and a `spec-invalid` Stop that nothing ended sent Delays for two days.
  # The steps drive the board reconcile on the test GitHost (test/support/adapters/git_host/fake.ex), then run the
  # Stop part of two Poller passes, with the recorded alert flow: one at the move, and one past the time budget of
  # each Cause.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes.
  use Cabbage.Feature, async: false, file: "conductor-382.feature"

  import Conductor.BoardActions, only: [drag_into_build: 1, reconcile: 0]

  alias Conductor.Adapters.Activepieces.Flow
  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.Core.Lifecycle.Checks.SpecValid
  alias Conductor.FakeAISession
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.StateKeeper.Stops
  alias Conductor.StateKeeperReads
  alias Conductor.Test.CardText

  # Mon 2026-12-07, 8:58 PM EST: the Clock's time of the Poller pass after the move, as on conductor#224.
  @now ~U[2026-12-08 01:58:03Z]

  # Two days later, past the time budget of each Cause.
  @later ~U[2026-12-10 01:58:03Z]

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    BoardActions.start_board()
  end

  defgiven ~r/^a Card whose issue is closed, in the Build column, with no Engineer session\z/,
           _,
           %{card: card} do
    Fake.close(card)
    :ok
  end

  defgiven ~r/^its text breaks a rule of SpecValid\z/, _, %{card: card} do
    Fake.write_card(card, CardText.valid(drop: "Story"))
    drag_into_build(card)
    reconcile()

    assert %{result: :fail} = StateKeeperReads.results(card)[SpecValid]
    assert FakeAISession.starts() == []
    :ok
  end

  defwhen ~r/^Conductor walks the Cards\z/, _, _context do
    for now <- [@now, @later] do
      StopsPass.run(now)
      Flow.with_flow(fn -> Oban.drain_queue(queue: :default) end)
    end

    :ok
  end

  defthen ~r/^the Card has no open Stop\z/, _, %{card: card} do
    {:ok, stops} = Stops.of_card(card)
    assert for(%{ended_at: nil} = stop <- stops, do: stop) == []
    :ok
  end

  defthen ~r/^the Owner gets no Delay for it\z/, _, %{card: card} do
    {:ok, stops} = Stops.of_card(card)
    assert for(%{delayed_at: %DateTime{}} = stop <- stops, do: stop) == []
    assert Flow.alerts(card) == []
    :ok
  end
end
