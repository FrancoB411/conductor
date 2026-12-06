defmodule Conductor.Features.Conductor207Test do
  # dendral/conductor#207: each Delay alerts the Owner with one message outside Gitea, an email that an Activepieces
  # flow sends. The ReportDelay Command posts it through the Activepieces Adapter, with the
  # `Delay` label and the comment of conductor#83.
  # The scenarios run as the tests of conductor#83 do: the board reconcile on the test GitHost
  # (test/support/adapters/git_host/fake.ex), the Engineer's state line in the test Engineer
  # (test/support/fake_ai_session.ex), and one Poller pass at a fixed time, then each Command it picked. The flow is the
  # recorded real answer of test/cassettes/activepieces_alert.json (Conductor.Adapters.Activepieces.Flow).
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes, and the steps change the
  # config of the Activepieces Adapter.
  use Cabbage.Feature, async: false, file: "conductor-207.feature"

  import Conductor.BoardActions, only: [drag_into_build: 1, reconcile: 0]
  import ExUnit.CaptureLog

  alias Conductor.Adapters.Activepieces.Flow
  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.FakeAISession
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.ObanUniqueJob
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.StateKeeper.Stops
  alias Conductor.Runtime.Storage.Stop

  # Fri 2026-12-04, 10:00 AM EST: the Engineer pushes and ends its turn while CI runs.
  @t0 ~U[2026-12-04 15:00:00Z]

  # The time budget of ci-running is 30 minutes (docs/decisions/20261204204344-a-delay-starts-one-alert.md).
  @past_budget 30 * 60 + 10

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    BoardActions.start_board()
  end

  # Scenario: A Delay sends one message

  defgiven ~r/^a Stop of Cause ci-running that passes its Time budget\z/, _, %{card: card} do
    open_ci_running(card)
  end

  defwhen ~r/^the StateKeeper records the Delay\z/, _, _context do
    Flow.with_flow(fn -> pass(later(@t0, @past_budget)) end)
  end

  defthen ~r/^the Activepieces Adapter posts one message that names the Card, the Cause and the start\z/,
          _,
          %{card: card} do
    assert [%Stop{cause: "ci-running", delayed_at: %DateTime{}}] = stops(card)
    assert_received {:alert_flow_got, %{"subject" => subject, "text" => text}}
    assert subject =~ card
    assert text =~ card
    assert text =~ "ci-running"
    assert text =~ "2026-12-04 15:00 UTC"
    refute text =~ "<!--"
    refute_received {:alert_flow_got, _message}

    # The alert on the Board stays as conductor#83 built it.
    assert "Delay" in Fake.labels(card)
    assert {:ok, [comment]} = Fake.comments(card)

    # After a restart of Conductor, a later pass and the same Delay picked again twice give the Owner no second
    # message, and the Card no second comment: the Delay is the fingerprint of the Command.
    [%Stop{id: stop}] = stops(card)

    delay = %{
      command: :report_delay,
      card: card,
      fingerprint: "#{card}:delay:#{stop}",
      text: comment
    }

    Flow.with_flow(fn ->
      :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
      {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)
      reconcile()
      pass(later(@t0, @past_budget + 60))

      assert ObanUniqueJob.enqueue(delay, "A test enqueues it.") == :dropped
      assert ObanUniqueJob.enqueue(delay, "A test enqueues it.") == :dropped
      pass(later(@t0, @past_budget + 120))
    end)

    refute_received {:alert_flow_got, _message}
    assert {:ok, [^comment]} = Fake.comments(card)
    :ok
  end

  # Scenario: No URL set sends nothing and fails nothing

  defgiven ~r/^no Activepieces URL in the settings\z/, _, %{card: card} do
    open_ci_running(card)
  end

  defwhen ~r/^a Delay is recorded\z/, _, _context do
    spy = fn conn ->
      send(self(), {:alert_flow_got, :any})
      Plug.Conn.send_resp(conn, 200, "{}")
    end

    log =
      capture_log(fn ->
        Flow.with_config([url: nil, req_options: [plug: spy]], fn ->
          pass(later(@t0, @past_budget))
        end)
      end)

    {:ok, %{log: log}}
  end

  defthen ~r/^Conductor adds the label and the comment as today, and logs one warning\z/,
          _,
          %{card: card, log: log} do
    assert [%Stop{cause: "ci-running", delayed_at: %DateTime{}}] = stops(card)
    assert "Delay" in Fake.labels(card)
    assert {:ok, [comment]} = Fake.comments(card)
    assert comment =~ "ci-running"
    refute_received {:alert_flow_got, _message}

    assert [warning] = Regex.scan(~r/\[warning\].*/, log)
    assert hd(warning) =~ card
    assert hd(warning) =~ "ACTIVEPIECES_ALERT_URL"
    :ok
  end

  # The Card is in Build with an open pull request whose CI runs, and its Engineer ends its turn at t0.
  defp open_ci_running(card) do
    drag_into_build(card)
    Fake.open_pull_request(card, "commit-1")
    Fake.set_ci(card, "pending")
    reconcile()

    FakeAISession.write_line(
      card,
      FakeAISession.state_line("Stop", @t0, %{"last_assistant_message" => "Pushed. CI runs."})
    )

    pass(later(@t0, 10))
    assert [%Stop{cause: "ci-running", began_at: @t0, delayed_at: nil}] = stops(card)
    :ok
  end

  # One Poller pass at `now`, then each Command it picked.
  defp pass(now) do
    StopsPass.run(now)
    Oban.drain_queue(queue: :default)
    :ok
  end

  defp later(time, seconds), do: DateTime.add(time, seconds)

  defp stops(card) do
    {:ok, stops} = Stops.of_card(card)
    stops
  end
end
