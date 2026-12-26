defmodule Conductor.Commands.ReportDelayTest do
  @moduledoc """
  ReportDelay alerts the Owner of a Delay once (lib/conductor/commands/report_delay.ex): one message through the
  Activepieces Adapter, and no label and no comment on the Card, as the Progress page shows the Delay (conductor#182).
  Integration level: the Command runs through
  ObanUniqueJob on the real database, with the fingerprint of the Delay that the CommandPicker gives it.
  """

  # Not async: the test GitHost is a named process, ObanUniqueJob writes to the shared sandbox, and the tests change the
  # config of the Activepieces Adapter.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.Activepieces.Flow
  alias Conductor.Adapters.GitHost
  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Commands.ReportDelay
  alias Conductor.Runtime.ObanUniqueJob
  alias Conductor.Scope

  @card "conductor#7"
  @text "<!-- from=conductor -->\nConductor saved a Delay: this Card is \"waiting on CI\" (`ci-running`)."

  @act "Approve the merge: write \"merge conductor#7\" in the TechLead's chat."

  # The Command as the CommandPicker picks it for a Delay (Conductor.Core.CommandPicker.show/1).
  @delay %{
    command: :report_delay,
    card: @card,
    fingerprint: "#{@card}:act:#{@act}",
    once_in: 24 * 3600,
    act: @act,
    title: "A page that loads fast",
    text: @text
  }

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    start_supervised!(Fake)
    Fake.add_card(@card)
    :ok
  end

  test "the same Delay picked twice posts one message, and writes nothing on the Card" do
    Flow.with_flow(fn ->
      assert ObanUniqueJob.enqueue(@delay, "A test enqueues it.") == :ok
      assert %{success: 1} = Oban.drain_queue(queue: :default)

      # The CommandPicker picks the same Delay again, also after a restart.
      assert ObanUniqueJob.enqueue(@delay, "A test enqueues it.") == :dropped
      assert %{success: 0} = Oban.drain_queue(queue: :default, with_scheduled: true)
    end)

    assert_received {:alert_flow_got,
                     %{"subject" => "Conductor needs you: A page that loads fast", "text" => text}}

    assert text ==
             @act <>
               "\n\nconductor#7: #{GitHost.card_link(@card)}" <>
               "\n\nConductor saved a Delay: this Card is \"waiting on CI\" (`ci-running`)."

    refute_received {:alert_flow_got, _message}
    assert Fake.labels(@card) == []
    assert Fake.comments(@card) == {:ok, []}
  end

  test "a flow that does not answer fails the job, and its next run sends one message" do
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

    Flow.with_flow(fn ->
      assert %{success: 1} = Oban.drain_queue(queue: :default, with_scheduled: true)
    end)

    assert_received {:alert_flow_got,
                     %{"subject" => "Conductor needs you: A page that loads fast"}}

    refute_received {:alert_flow_got, _message}
    assert Fake.comments(@card) == {:ok, []}
  end

  # conductor#782: a job that Oban kept before it names no act and no title.
  test "a job of the old form still sends its message, under the name of the Card" do
    old = %{command: :report_delay, card: @card, fingerprint: "#{@card}:delay:42", text: @text}

    Flow.with_flow(fn ->
      assert ObanUniqueJob.enqueue(old, "A test enqueues it.") == :ok
      assert %{success: 1} = Oban.drain_queue(queue: :default)
    end)

    assert_received {:alert_flow_got,
                     %{"subject" => "Conductor needs you: conductor#7", "text" => text}}

    assert "Read the last comment of the Card.\n\n" <> _rest = text
  end

  test "the email that the TechLead does not answer links each Card of the list, and no page of the TechLead" do
    params = %{
      card: "tech-lead",
      act: "Look.",
      title: "it is gone",
      text: "Unread:\n\n1. conductor#7 CI failed."
    }

    Flow.with_flow(fn -> assert ReportDelay.run(Scope.system(), params) == :ok end)

    assert_received {:alert_flow_got, %{"text" => text}}
    assert text == "Look.\n\nUnread:\n\n1. conductor#7 (#{GitHost.card_link(@card)}) CI failed."
  end

  test "an Engineer's Scope may not report a Delay, and sends nothing" do
    engineer = %Scope{account: "engineer-1", role: :engineer}

    assert Flow.with_flow(fn -> ReportDelay.run(engineer, %{card: @card, text: @text}) end) ==
             {:error, :unauthorized}

    refute_received {:alert_flow_got, _message}
    assert Fake.labels(@card) == []
  end
end
