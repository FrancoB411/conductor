defmodule Conductor.Commands.ReportDelayTest do
  @moduledoc """
  ReportDelay alerts the Owner of a Delay once (lib/conductor/commands/report_delay.ex): the `Delay` label, one
  comment, and last one message through the Activepieces Adapter. Integration level: the Command runs through
  ObanUniqueJob on the real database, with the fingerprint of the Delay that the CommandPicker gives it.
  """

  # Not async: the test GitHost is a named process, ObanUniqueJob writes to the shared sandbox, and the tests change the
  # config of the Activepieces Adapter.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.Activepieces.Flow
  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Commands.ReportDelay
  alias Conductor.Runtime.ObanUniqueJob
  alias Conductor.Scope

  @card "conductor#7"
  @text "<!-- from=conductor -->\nConductor saved a Delay: this Card is \"waiting on CI\" (`ci-running`)."

  # The Command as the CommandPicker picks it for the Delay of Stop 42 (Conductor.Core.CommandPicker.show/1).
  @delay %{command: :report_delay, card: @card, fingerprint: "#{@card}:delay:42", text: @text}

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    start_supervised!(Fake)
    Fake.add_card(@card)
    :ok
  end

  test "the same Delay picked twice posts one message, also when its comment fails once" do
    Fake.fail_comment_once(@card, :gitea_down)

    Flow.with_flow(fn ->
      assert ObanUniqueJob.enqueue(@delay, "A test enqueues it.") == :ok
      assert %{failure: 1} = Oban.drain_queue(queue: :default)
      refute_received {:alert_flow_got, _message}

      # Oban runs the failed job again, and the CommandPicker picks the same Delay again.
      assert %{success: 1} = Oban.drain_queue(queue: :default, with_scheduled: true)
      assert ObanUniqueJob.enqueue(@delay, "A test enqueues it.") == :dropped
      assert %{success: 0} = Oban.drain_queue(queue: :default, with_scheduled: true)
    end)

    assert_received {:alert_flow_got,
                     %{"subject" => "Conductor: a Delay on conductor#7", "text" => text}}

    assert text ==
             "conductor#7\n\nConductor saved a Delay: this Card is \"waiting on CI\" (`ci-running`)."

    refute_received {:alert_flow_got, _message}
    assert "Delay" in Fake.labels(@card)
    assert Fake.comments(@card) == {:ok, [@text]}
  end

  test "a flow that does not answer fails the job, and its next run sends one message and no second comment" do
    me = self()

    down = fn conn ->
      send(me, :flow_down)
      Plug.Conn.send_resp(conn, 503, "")
    end

    assert ObanUniqueJob.enqueue(@delay, "A test enqueues it.") == :ok

    Flow.with_config([url: Flow.url(), req_options: [plug: down]], fn ->
      assert %{failure: 1} = Oban.drain_queue(queue: :default)
    end)

    assert_received :flow_down
    assert "Delay" in Fake.labels(@card)
    assert Fake.comments(@card) == {:ok, [@text]}

    Flow.with_flow(fn ->
      assert %{success: 1} = Oban.drain_queue(queue: :default, with_scheduled: true)
    end)

    assert_received {:alert_flow_got, %{"subject" => "Conductor: a Delay on conductor#7"}}
    refute_received {:alert_flow_got, _message}
    assert Fake.comments(@card) == {:ok, [@text]}
  end

  test "an Engineer's Scope may not report a Delay, and sends nothing" do
    engineer = %Scope{account: "engineer-1", role: :engineer}

    assert Flow.with_flow(fn -> ReportDelay.run(engineer, %{card: @card, text: @text}) end) ==
             {:error, :unauthorized}

    refute_received {:alert_flow_got, _message}
    assert Fake.labels(@card) == []
  end
end
