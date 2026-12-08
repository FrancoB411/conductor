defmodule Conductor.Features.Conductor349Test do
  # dendral/conductor#349: a line that starts with a grant grants, whatever words follow it; a grant in the middle of
  # a line grants nothing (docs/decisions/0020-tool-policy.md). The Owner's line comes through the TechLead's
  # UserPromptSubmit hook, as it does in the chat, and the tool call goes through the real Endpoint's MCP route. The
  # GitHost is the Fake.
  #
  # Each Card of a scenario maps to a new test Card, so no grant of another test meets it.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper is a named process.
  use Cabbage.Feature, async: false, file: "conductor-349.feature"

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Test.APIRequests
  alias Conductor.Test.LinuxUserHeader
  alias Conductor.Tokens

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    start_supervised!(Fake)
    # The API reads the time from the StateKeeper (conductor#126).
    APIRequests.clock_fact()
  end

  # The Owner's line, with the name of the scenario's Card changed to a new test Card.
  defgiven ~r/^the Owner writes "(?<line>[^"]+)"(?: in the TechLead chat)?\z/,
           %{line: line},
           _state do
    [name] = Regex.run(~r/[\w-]+#\d+/, line)
    card = "conductor##{System.unique_integer([:positive])}"
    Fake.add_card(card)
    Fake.move(card, "Ready")
    # 201 for a line that grants, 200 for a line that grants nothing.
    conn = APIRequests.chat_line(tech_lead(), String.replace(line, name, card))
    assert conn.status in [200, 201]
    reply = Jason.decode!(conn.resp_body)
    {:ok, %{card: card, prompt_reply: reply}}
  end

  defwhen ~r/^the TechLead calls move_into_build for [\w-]+#\d+\z/,
          _,
          %{card: card} do
    reply = APIRequests.call_tool(tech_lead(), "move_into_build", %{card: card})
    Oban.drain_queue(queue: :default)
    {:ok, %{reply: reply}}
  end

  defthen ~r/^Conductor moves the Card into Build\z/, _, %{card: card} = state do
    assert %{"granted" => [%{"rule" => "move_into_build", "card" => ^card}]} = state.prompt_reply
    assert %{"isError" => false} = state.reply
    assert Fake.moves(card) == ["Ready", "Build"]
    assert Fake.column(card) == {:ok, "Build"}
  end

  defthen ~r/^Conductor refuses it and names the line for the Owner to write\z/,
          _,
          %{card: card} = state do
    assert %{"granted" => nil} = state.prompt_reply
    assert %{"isError" => true, "content" => [%{"text" => text}]} = state.reply
    assert %{"error" => "forbidden", "reason" => reason} = Jason.decode!(text)
    assert reason =~ ~s("move #{card} into Build")
    assert Fake.column(card) == {:ok, "Ready"}
  end

  # The TechLead's request to the API, as its Linux user and its token.
  defp tech_lead,
    do:
      APIRequests.as(
        Phoenix.ConnTest.build_conn(),
        LinuxUserHeader.conductor(),
        Tokens.tech_lead()
      )
end
