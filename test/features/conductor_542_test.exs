defmodule Conductor.Features.Conductor542Test do
  # dendral/conductor#542: an empty StateKeeper ended each open Stop at the first Clock Fact, as a Card that it held no
  # Facts of was "not open". The Card's next read opened a new Stop with a new id, so the Owner got each Delay email
  # again. And an idle Engineer that had just opened its pull request waited "on the Owner" until the GitHost Sensor
  # read the pull request. Now an unread Card, or an unread pull request, is `:unknown`, and the open Stop stays.
  # Each scenario runs the Sensors on the test GitHost (test/support/adapters/git_host/fake.ex) and the test Engineer
  # (test/support/fake_ai_session.ex). Step patterns end with \z, never a dollar sign: Gitea's fill changes every
  # dollar sign in test/**.
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes.
  use Cabbage.Feature, async: false, file: "conductor-542.feature"

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.FakeAISession
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.Sensors.Board
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.StateKeeper.Stops
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.Runtime.Storage.Stop

  @t0 ~U[2026-12-18 15:00:00Z]

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    BoardActions.start_board()
  end

  # Scenario: Conductor starts empty while a Stop is open

  defgiven ~r/^a Card with an open Stop that became a Delay, and the StateKeeper holds no Facts of the Card\z/,
           _,
           %{card: card} do
    # The ci-failed budget is 15 minutes: the Stop became a Delay then.
    {:ok, %{stop: unread_with_stop(card, later(@t0, 900))}}
  end

  defwhen ~r/^the first Clock Fact comes\z/, _, _context do
    StopsPass.run(later(@t0, 960))
    :ok
  end

  defthen ~r/^the Stop stays open with the same id, and Conductor picks no report_delay Command\z/,
          _,
          %{card: card, stop: stop} do
    assert open_stop(card).id == stop.id
    assert jobs(card, "report_delay") == []
    :ok
  end

  # Scenario: The Board Sensor reads the Card

  defgiven ~r/^a Card with an open Stop, and the StateKeeper holds no Facts of the Card\z/,
           _,
           %{card: card} do
    {:ok, %{stop: unread_with_stop(card, nil)}}
  end

  defwhen ~r/^the Board Sensor reads the Card from Gitea, and the Card still waits on the same Cause\z/,
          _,
          %{card: card} do
    # The first Clock Fact comes before the first Board read, as after a start of Conductor.
    StopsPass.run(later(@t0, 60))
    :ok = Board.read_all()
    Oban.drain_queue(queue: :default)
    assert Enum.member?(StateKeeper.cards(), card)
    StopsPass.run(later(@t0, 120))
    :ok
  end

  defthen ~r/^the Stop stays open with the same id\z/, _, %{card: card, stop: stop} do
    assert %{id: id, cause: "ci-failed"} = open_stop(card)
    assert id == stop.id
    assert length(all_stops(card)) == 1
    :ok
  end

  # Scenario: The Engineer opened a pull request that Conductor has not read

  defgiven ~r/^an idle Engineer of a Card in Build whose newest hook came after the GitHost Sensor's newest read of the Card\z/,
           _,
           %{card: card} do
    :ok = Fake.move(card, "Build")
    FakeAISession.start(card, "the Engineer's first prompt")
    StopsPass.run(@t0)
    :ok = Board.read_all()
    Oban.drain_queue(queue: :default)

    # The Engineer opens its pull request and ends its turn. No Sensor reads the pull request yet.
    Fake.open_pull_request(card, "commit-1")
    HookPass.send(card, "Stop", later(@t0, 30), %{"last_assistant_message" => "PR open."})
    :ok
  end

  defwhen ~r/^a Clock Fact comes\z/, _, _context do
    StopsPass.run(later(@t0, 60))
    :ok
  end

  defthen ~r/^the Card gets no owner-decision Stop\z/, _, %{card: card} do
    assert all_stops(card) == []

    # The next read of the Card gives the pull request: the Card waits on its CI, still not on the Owner.
    :ok = Board.read_all()
    Oban.drain_queue(queue: :default)
    StopsPass.run(later(@t0, 90))
    refute "owner-decision" in for(stop <- all_stops(card), do: stop.cause)
    :ok
  end

  # A Card in Build whose pull request failed CI and whose Engineer is idle since @t0, with an open `ci-failed` Stop
  # since that hook that became a Delay at `delayed_at` (nil for none). Conductor never read the Card, as after a start
  # with no saved copy (conductor#545). The idle hook comes first: its Clock Fact runs before the Stop exists.
  defp unread_with_stop(card, delayed_at) do
    :ok = Fake.move(card, "Build")
    Fake.open_pull_request(card, "commit-1")
    Fake.ci_failed(card)
    FakeAISession.start(card, "the Engineer's first prompt")
    HookPass.send(card, "Stop", @t0, %{"last_assistant_message" => "CI failed."})
    refute Enum.member?(StateKeeper.cards(), card)

    Repo.insert!(%Stop{
      card: card,
      cause: "ci-failed",
      text: "CI failed.",
      began_at: @t0,
      delayed_at: delayed_at
    })
  end

  # The jobs of `command` of `card` that Oban holds: queued, or run by the drain of a step.
  defp jobs(card, command),
    do:
      for(%{args: %{"card" => ^card, "command" => ^command}} = job <- Repo.all(Oban.Job), do: job)

  defp all_stops(card) do
    {:ok, stops} = Stops.of_card(card)
    stops
  end

  defp open_stop(card), do: Enum.find(all_stops(card), &(&1.ended_at == nil))

  defp later(time, seconds), do: DateTime.add(time, seconds)
end
