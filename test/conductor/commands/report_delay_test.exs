defmodule Conductor.Commands.ReportDelayTest do
  @moduledoc """
  ReportDelay alerts the Owner of a Delay once (lib/conductor/commands/report_delay.ex): the `Delay` label, one
  message through the Activepieces Adapter, and one comment, which comes last as the receipt of the alert.
  """

  # Not async: the test GitHost is a named process, and the tests change the config of the Activepieces Adapter.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.Activepieces.Flow
  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Commands.ReportDelay
  alias Conductor.Scope

  @card "conductor#7"
  @text "<!-- from=conductor -->\nConductor saved a Delay: this Card is \"waiting on CI\" (`ci-running`)."

  setup do
    start_supervised!(Fake)
    Fake.add_card(@card)
    :ok
  end

  test "a flow that does not answer fails the run with no comment, and the next run sends one message" do
    me = self()

    down = fn conn ->
      send(me, :flow_down)
      Plug.Conn.send_resp(conn, 503, "")
    end

    assert {:error, "the Activepieces flow answered HTTP 503"} =
             Flow.with_config([url: Flow.url(), req_options: [plug: down]], fn ->
               ReportDelay.run(Scope.system(), %{card: @card, text: @text})
             end)

    assert_received :flow_down
    assert "Delay" in Fake.labels(@card)
    assert Fake.comments(@card) == {:ok, []}

    Flow.with_flow(fn ->
      assert :ok = ReportDelay.run(Scope.system(), %{card: @card, text: @text})
      assert :ok = ReportDelay.run(Scope.system(), %{card: @card, text: @text})
    end)

    assert_received {:alert_flow_got,
                     %{"subject" => "Conductor: a Delay on conductor#7", "text" => text}}

    assert text ==
             "conductor#7\n\nConductor saved a Delay: this Card is \"waiting on CI\" (`ci-running`)."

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
