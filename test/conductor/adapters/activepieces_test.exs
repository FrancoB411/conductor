defmodule Conductor.Adapters.ActivepiecesTest do
  @moduledoc """
  The Activepieces Adapter posts one message to the alert flow (lib/conductor/adapters/activepieces.ex). The contract
  test replays the recorded real answer of the flow (test/cassettes/activepieces_alert.json).
  """

  # Not async: each test changes the config of the Adapter.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.Activepieces
  alias Conductor.Adapters.Activepieces.Flow

  @message %{subject: "Conductor: a Delay on conductor#1", text: "conductor#1\n\nA Delay."}

  test "contract: the flow takes the message, and the Adapter posts the fields that the recording holds" do
    assert Flow.with_flow(fn -> Activepieces.notify(@message) end) == :ok
    assert_received {:alert_flow_got, sent}
    assert Map.keys(sent) |> Enum.sort() == Flow.recorded_body() |> Map.keys() |> Enum.sort()
    assert sent == %{"subject" => @message.subject, "text" => @message.text}
  end

  test "with no webhook in the config, it posts nothing" do
    assert Flow.with_config([url: nil], fn -> Activepieces.notify(@message) end) ==
             {:error, :no_url}

    assert Flow.with_config([url: ""], fn -> Activepieces.notify(@message) end) ==
             {:error, :no_url}
  end

  test "an answer that is not 2xx fails, and the error does not name the webhook" do
    down = fn conn -> Plug.Conn.send_resp(conn, 502, "") end

    assert {:error, why} =
             Flow.with_config([url: Flow.url(), req_options: [plug: down]], fn ->
               Activepieces.notify(@message)
             end)

    assert why == "the Activepieces flow answered HTTP 502"
  end

  test "a flow that does not answer fails, and the error does not name the webhook" do
    gone = fn conn -> Req.Test.transport_error(conn, :econnrefused) end

    assert {:error, why} =
             Flow.with_config([url: Flow.url(), req_options: [plug: gone]], fn ->
               Activepieces.notify(@message)
             end)

    assert why =~ "the Activepieces flow did not answer"
    refute why =~ "webhooks"
  end
end
