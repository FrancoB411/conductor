defmodule Conductor.Features.Conductor649Test do
  # conductor#649: after each Deploy the new copy of Conductor read a Fact that no Sensor read yet as a real
  # value. A Card with no column yet ended its open blocked Stop and started it again, an Engineer's token "ended" as
  # its Card was "in no column", a cleared blocker gave conductor-error at once from an 8 hours old Command, an old
  # failed tell_engineer kept its conductor-error through a restart of the Engineer, and a restarted Engineer got
  # engineer-not-started while the new copy refused its hooks. Now a Card that the Board Sensor did not read since the
  # start is unknown, and each wait on Conductor counts from the read that first showed it.
  # Each scenario drives Cards through the test GitHost (test/support/adapters/git_host/fake.ex), the job queue and
  # the Clock, as the tests of conductor#542 and conductor#600 do. A Card that the StateKeeper holds no Facts of is a
  # Card after a start of Conductor: the StateKeeper keeps no copy of them (conductor#545).
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes.
  use Cabbage.Feature, async: false, file: "conductor-649.feature"

  import Phoenix.ConnTest
  import Plug.Conn, only: [get_resp_header: 2]
  import Conductor.Test.APIRequests, only: [as: 3]

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.FakeAISession
  alias Conductor.Inputs.Sensors.GitHost
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.CommandJobs
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.StateKeeper.Stops
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.Runtime.Storage.Stop
  alias Conductor.Test.LinuxUserHeader
  alias Conductor.Test.TokenFiles

  @endpoint ConductorWeb.Endpoint

  @t0 ~U[2026-12-21 00:12:00Z]

  # The start budget of Rule 10: 5 minutes from the start job.
  @start_budget 300

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    BoardActions.start_board()
  end

  # Scenario: A Deploy keeps an open Stop

  defgiven ~r/^Dendral-Platform#832 has an open blocked Stop\z/, _, %{card: card} do
    blocker = blocked_in(card, "Build")

    stop =
      Repo.insert!(%Stop{
        card: card,
        cause: "blocked",
        text: "Waits on #{blocker}.",
        began_at: @t0,
        delayed_at: later(@t0, 3600)
      })

    refute Enum.member?(StateKeeper.cards(), card)
    {:ok, %{stop: stop}}
  end

  defwhen ~r/^Conductor deploys and the new copy takes the lock\z/, _, %{card: card} do
    # The new copy starts empty. Its first Clock Fact comes before any read.
    StopsPass.run(later(@t0, 7200))

    # The Board reconcile reads the Card: first the GitHost Sensor, then its column. A Clock Fact comes between them.
    :ok = GitHost.read(card)
    StopsPass.run(later(@t0, 7205))
    :ok = BoardActions.read_column(card)
    StopsPass.run(later(@t0, 7210))
    :ok
  end

  defthen ~r/^the Stop keeps its id and its start time, and no alert goes out\z/,
          _,
          %{card: card, stop: stop} do
    assert [%Stop{id: id, began_at: began_at, ended_at: nil, cause: "blocked"}] = all_stops(card)
    assert id == stop.id
    assert DateTime.compare(began_at, @t0) == :eq
    assert CommandJobs.of(card, "report_delay") == []
    :ok
  end

  # Scenario: An Engineer's token works through a Deploy

  defgiven ~r/^the Engineer of a Card in Build calls a conductor tool\z/, _, %{card: card} do
    :ok = Fake.move(card, "Build")
    {:ok, %{call: fn -> get(engineer(card), "/api/queries/card", %{"card" => card}) end}}
  end

  defgiven ~r/^the new copy has not read the Board yet\z/, _, %{card: card} do
    refute Enum.member?(StateKeeper.cards(), card)
    :ok
  end

  defwhen ~r/^the call reaches the API\z/, _, %{call: call} do
    {:ok, %{reply: call.()}}
  end

  defthen ~r/^the API answers "retry", not "ended", and the call works after the first Board read\z/,
          _,
          %{card: card, reply: reply, call: call} do
    assert %{"error" => "unavailable", "reason" => reason} = json_response(reply, 503)
    assert reason =~ "retry"
    refute reason =~ "ended"
    assert get_resp_header(reply, "retry-after") != []

    # A partial read is no Board read yet: the column comes last.
    :ok = GitHost.read(card)
    assert json_response(call.(), 503)

    :ok = BoardActions.read_column(card)
    assert json_response(call.(), 200)
    :ok
  end

  # Scenario: A cleared blocker starts no false error

  defgiven ~r/^the blocker of a Card merged, and the Card's newest done Command is 8 hours old\z/,
           _,
           %{card: card} do
    blocker = blocked_in(card, "Review")

    CommandJobs.completed(
      %{command: :move_into_build, card: card, fingerprint: card <> ":move-1"},
      later(@t0, -8 * 3600)
    )

    StopsPass.run(@t0)
    read(card)
    StopsPass.run(later(@t0, 10))
    assert causes(card) == ["blocked"]

    # The blocker merges, and the next read of the Card finds it closed.
    Fake.close(blocker)
    read(card)
    :ok
  end

  defwhen ~r/^the Clock Fact comes 1 minute later\z/, _, _context do
    StopsPass.run(later(@t0, 70))
    StopsPass.run(later(@t0, 80))
    :ok
  end

  defthen ~r/^no conductor-error Stop starts\z/, _, %{card: card} do
    refute "conductor-error" in causes(card)
    :ok
  end

  # Scenario: A restart of the Engineer ends a stale error

  defgiven ~r/^a conductor-error Stop from a tell_engineer that failed with not_running\z/,
           _,
           %{card: card} do
    :ok = Fake.move(card, "Build")
    Fake.open_pull_request(card, "commit-1")
    StopsPass.run(@t0)
    read(card)
    CommandJobs.cancel(card, "start_engineer")

    CommandJobs.discarded(
      %{command: :tell_engineer, card: card, fingerprint: card <> ":tell-1"},
      later(@t0, 5),
      "{:error, :not_running}"
    )

    StopsPass.run(later(@t0, 10))
    assert "conductor-error" in open_causes(card)
    :ok
  end

  defwhen ~r/^restart_engineer is done and the Engineer pushes a commit\z/, _, %{card: card} do
    CommandJobs.completed(
      %{command: :restart_engineer, card: card, fingerprint: card <> ":restart-1"},
      later(@t0, 60)
    )

    Fake.push(card, "commit-2")
    read(card)
    StopsPass.run(later(@t0, 120))
    :ok
  end

  defthen ~r/^the conductor-error Stop ends\z/, _, %{card: card} do
    refute "conductor-error" in open_causes(card)
    :ok
  end

  # Scenario: A restarted Engineer is not "did not start" before its first hook

  defgiven ~r/^restart_engineer is done for a Card\z/, _, %{card: card} do
    :ok = Fake.move(card, "Build")
    Fake.open_pull_request(card, "commit-1")

    CommandJobs.completed(
      %{command: :restart_engineer, card: card, fingerprint: card <> ":restart-1"},
      @t0
    )

    # The restart ran: the Engineer's new session runs, and the Engineers Sensor names it.
    :ok = FakeAISession.start(card, "The first prompt.")
    :ok
  end

  defgiven ~r/^the API has refused no hook of it\z/, _, %{card: card} do
    # No hook of the Engineer reached the StateKeeper: the new copy did not hold the Card.
    refute Enum.member?(StateKeeper.cards(), card)
    :ok
  end

  defwhen ~r/^5 minutes pass with no hook because the new copy has not read the Card yet\z/,
          _,
          %{card: card} do
    StopsPass.run(later(@t0, 60))

    # The GitHost Sensor reads the Card, but the Board Sensor has not sent its column yet: the read is partial.
    :ok = GitHost.read(card)
    assert StateKeeper.column(card) == :unknown

    # The start budget from the restart passes before the new copy reads the whole Card.
    StopsPass.run(later(@t0, @start_budget + 5))
    StopsPass.run(later(@t0, @start_budget + 30))
    refute "engineer-not-started" in causes(card)

    # The first Board read since the start: the start budget now runs from it, as the API refused each hook before it.
    :ok = BoardActions.read_column(card)
    StopsPass.run(later(@t0, @start_budget + 40))
    StopsPass.run(later(@t0, @start_budget + 50))
    :ok
  end

  defthen ~r/^no engineer-not-started Stop starts\z/, _, %{card: card} do
    refute "engineer-not-started" in causes(card)
    :ok
  end

  # `card` in `column`, blocked by an open Card of its own: the walk stops at NoBlockers. The blocker.
  defp blocked_in(card, column) do
    blocker = "conductor##{System.unique_integer([:positive])}"
    Fake.add_card(blocker)
    Fake.link_blocker(card, blocker)
    :ok = Fake.move(card, column)
    blocker
  end

  # One read of the Board reconcile of `card`: the GitHost Sensor, then its column.
  defp read(card) do
    :ok = GitHost.read(card)
    :ok = BoardActions.read_column(card)
  end

  # The Engineer of `card`, with its Linux user and its token.
  defp engineer(card),
    do: as(build_conn(), LinuxUserHeader.card_user(card), TokenFiles.engineer(card))

  defp causes(card), do: for(stop <- all_stops(card), do: stop.cause)

  defp open_causes(card), do: for(%{ended_at: nil} = stop <- all_stops(card), do: stop.cause)

  defp all_stops(card) do
    {:ok, stops} = Stops.of_card(card)
    stops
  end

  defp later(time, seconds), do: DateTime.add(time, seconds)
end
