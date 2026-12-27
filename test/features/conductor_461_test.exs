defmodule Conductor.Features.Conductor461Test do
  # dendral/conductor#461: a "yes" grants only the move that the last line of the TechLead's last reply asks about, as
  # "Start card <repo>#<n>: <title>?". The TechLead's reply goes through the real Endpoint's Stop hook, and the Owner's
  # line through the TechLead's UserPromptSubmit hook, as in the chat (guides/architecture/boundary.md, rules 1 and 2).
  # The GitHost is the Fake.
  #
  # The scenario "The offer outlives a restart" keeps the rule "The StateKeeper records only Facts"
  # (guides/architecture/loop-and-state.md): the offer derives from the `EngineerHook` Fact of the `Stop`, which the
  # StateKeeper saves and reads back at its start, so no offer lives in memory only.
  #
  # Each number of a scenario maps to a new number, so no Card or grant of another test meets it.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the test restarts the StateKeeper, a named process.
  use Cabbage.Feature, async: false, file: "conductor-461.feature"

  import Phoenix.ConnTest

  import Conductor.Test.APIRequests,
    only: [call_tool: 3, chat_line: 2, clock_fact: 0, move_grants: 0, tech_lead_reply: 2]

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Runtime.StateKeeper

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    tech_lead = Conductor.Test.APIRequests.tech_lead_chat()
    start_supervised!(Fake)
    {:ok, %{tech_lead: tech_lead}}
  end

  # Scenarios: Yes to the asked move, Yes to another question, The offer outlives a restart

  defgiven ~r/^the TechLead's last reply ends with (?:the line )?"(?<line>[^"]+)"\z/,
           %{line: line},
           %{tech_lead: tech_lead} do
    {line, numbers} = numbered(line)
    # A line before the last one names a Card too, and it is no offer: only the last line counts.
    reply(
      "I read the Card.\n\nStart card conductor##{test_number()}: An earlier Card?\n\n" <> line,
      tech_lead
    )

    {:ok, %{numbers: numbers}}
  end

  # Scenario: An old offer

  defgiven ~r/^the TechLead's reply before the last one ended with "(?<line>[^"]+)"\z/,
           %{line: line},
           %{tech_lead: tech_lead} do
    {line, numbers} = numbered(line)
    reply("I read the Card.\n\n" <> line, tech_lead)
    assert %{"granted" => nil} = json_response(chat_line(tech_lead, "tell me more first"), 200)
    {:ok, %{numbers: numbers}}
  end

  defgiven ~r/^its last reply asked nothing\z/, _, %{tech_lead: tech_lead} do
    reply("The Engineer waits for the milestone. I hold the Card in Ready.", tech_lead)
    :ok
  end

  # Scenario: The offer outlives a restart

  defgiven ~r/^Conductor restarted after that reply\z/, _, _ do
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)
    # The new StateKeeper reads the time from the next Clock Fact, as after a start.
    :ok = clock_fact()
    :ok
  end

  defwhen ~r/^the Owner types "(?<line>[^"]+)"\z/, %{line: line}, %{tech_lead: tech_lead} do
    before = move_grants()
    {:ok, %{reply: chat_line(tech_lead, line), before: before}}
  end

  defthen ~r/^the TechLead may move conductor#(?<n>\d+) into Build once\z/,
          %{n: n},
          %{numbers: numbers, reply: reply, tech_lead: tech_lead} do
    card = "conductor##{numbers[n]}"
    assert %{"granted" => granted} = json_response(reply, 201)
    assert [%{"rule" => "move_into_build", "card" => ^card, "count" => 1}] = List.wrap(granted)

    # The "yes" started a turn, so a second "yes" grants nothing.
    assert %{"granted" => nil} = json_response(chat_line(tech_lead, "yes"), 200)

    assert %{"isError" => false} = call_tool(tech_lead, "move_into_build", %{card: card})
    Oban.drain_queue(queue: :default)
    assert Fake.moves(card) == ["Build"]

    # The grant is spent: a second call finds none, and the Card moves once.
    assert %{"isError" => true} = call_tool(tech_lead, "move_into_build", %{card: card})
    Oban.drain_queue(queue: :default)
    assert Fake.moves(card) == ["Build"]
    refute Enum.any?(move_grants(), &(&1.card == card))
  end

  # No Card that a reply of the TechLead named holds a grant: neither the old offer nor one above the last line.
  defthen ~r/^Conductor grants nothing\z/, _, %{reply: reply, before: before} = step_state do
    assert %{"granted" => nil, "reason" => "no move is offered" <> _why} =
             json_response(reply, 200)

    named = for {_n, number} <- Map.get(step_state, :numbers, %{}), do: "conductor##{number}"
    assert move_grants() == before
    assert Enum.filter(move_grants(), &(&1.card in named)) == []
  end

  # Ends a turn of the TechLead with `reply`; the scan passes it, so the Sensor records the `Stop`.
  defp reply(reply, tech_lead),
    do: assert(%{"checked" => true} = json_response(tech_lead_reply(tech_lead, reply), 200))

  # `line` with each number of a Card in it mapped to a new number, which the Fake holds as a Card.
  defp numbered(line) do
    numbers = for [_all, n] <- Regex.scan(~r/#(\d+)/, line), into: %{}, do: {n, test_number()}

    line =
      Enum.reduce(numbers, line, fn {n, number}, line ->
        Fake.add_card("conductor##{number}")
        String.replace(line, "##{n}", "##{number}")
      end)

    {line, numbers}
  end

  # A number that no other test's Card holds.
  defp test_number, do: 900_000 + System.unique_integer([:positive])
end
