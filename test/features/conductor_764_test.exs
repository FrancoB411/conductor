defmodule Conductor.Features.Conductor764Test do
  # dendral/conductor#764: a Deploy lost the first hook of an Engineer, its prompt, and each later tool call changed no
  # state. So the Card of a working Engineer got the Stop `engineer-not-started`.
  # The hooks go through the API with the Engineer's token, as the hook script sends them. The first one gets a 503,
  # as from a new copy that has not read the Board yet (conductor#649), and the script sends no hook again.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes.
  use Cabbage.Feature, async: false, file: "conductor-764.feature"

  import Phoenix.ConnTest
  import Plug.Conn, only: [put_req_header: 3]
  import Conductor.Test.APIRequests, only: [as: 3]

  alias Conductor.BoardActions
  alias Conductor.Core.EngineerState
  alias Conductor.Core.Facts.SessionEnd
  alias Conductor.FakeAISession
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.StartJobs
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.StateKeeper.Stops
  alias Conductor.Runtime.Storage.Stop
  alias Conductor.StateKeeperReads
  alias Conductor.Test.LinuxUserHeader
  alias Conductor.Test.TokenFiles

  @endpoint ConductorWeb.Endpoint

  # Fri 2026-12-25, 2:53:19 PM EST: the start of the Engineer of conductor#761.
  @t0 ~U[2026-12-25 19:53:19Z]
  @start_budget 300

  # The ids of two sessions of Claude Code.
  @older "84ec2d29-d487-49ea-b33c-29e443db27ee"
  @newer "2a29f0e5-aba2-4d5c-aa6a-93058db4d7e5"

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    BoardActions.start_board()
  end

  # Scenario: The first hook of an Engineer is lost

  defgiven ~r/^an Engineer whose first prompt hook never reached Conductor\z/, _, %{card: card} do
    StopsPass.run(@t0)
    # The new copy has not read the Card yet, so it refuses the hook.
    refute card in StateKeeper.cards()
    assert json_response(prompt(card, @newer), 503)
    start(card)
    assert StateKeeperReads.session(card) == nil
    :ok
  end

  defwhen ~r/^a tool call of its session ends\z/, _, %{card: card} do
    pass(20)
    assert json_response(tool_ends(card, @newer), 200)
    :ok
  end

  defthen ~r/^Conductor shows the Engineer as working\z/, _, %{card: card} do
    assert works?(card)
    :ok
  end

  defthen ~r/^the Card has no item "Engineer did not start"\z/, _, %{card: card} do
    pass(@start_budget + 60)
    assert stops(card) == []
    :ok
  end

  # Scenario: The item is open already

  defgiven ~r/^a Card with the open item "Engineer did not start"\z/, _, %{card: card} do
    start(card)
    pass(@start_budget + 60)
    assert [%Stop{cause: "engineer-not-started", ended_at: nil}] = stops(card)
    :ok
  end

  defwhen ~r/^a tool call of the new session ends\z/, _, %{card: card} do
    pass(@start_budget + 70)
    assert json_response(tool_ends(card, @newer), 200)
    pass(@start_budget + 75)
    :ok
  end

  defthen ~r/^the item ends, and the Card shows the Engineer as working\z/, _, %{card: card} do
    assert [%Stop{cause: "engineer-not-started", ended_at: %DateTime{}, ended_by: "engineer"}] =
             stops(card)

    assert works?(card)
    :ok
  end

  # Scenario: The Engineer is really gone

  defgiven ~r/^a start of an Engineer whose session sends no hook\z/, _, %{card: card} do
    start(card)
    :ok
  end

  defwhen ~r/^the start budget passes\z/, _, %{card: card} do
    pass(@start_budget - 1)
    assert stops(card) == []
    pass(@start_budget)
    :ok
  end

  defthen ~r/^the Card has the item "Engineer did not start", as today\z/, _, %{card: card} do
    assert [%Stop{cause: "engineer-not-started", ended_at: nil, began_at: began_at}] = stops(card)
    assert began_at == at(@start_budget)
    :ok
  end

  # Scenario: A subagent ends a tool call

  defgiven ~r/^an Engineer with no known state\z/, _, %{card: card} do
    start(card)
    assert StateKeeperReads.session(card) == nil
    :ok
  end

  defwhen ~r/^a tool call of one of its subagents ends\z/, _, %{card: card} do
    reply = tool_ends(card, @newer, %{"agent_id" => "ab290bf59aba92981"})
    assert json_response(reply, 200)
    :ok
  end

  # Scenario: An old session sends a late hook

  defgiven ~r/^an Engineer whose Card has a newer session\z/, _, %{card: card} do
    start(card)
    assert json_response(prompt(card, @older), 200)

    # The older session ends, and the newer one has sent no hook yet.
    :ok =
      StateKeeper.update(%SessionEnd{
        card: card,
        exit_code: 129,
        started_at: DateTime.to_unix(@t0),
        ended_at: DateTime.to_unix(@t0),
        tokens: nil
      })

    pass(1)
    :ok
  end

  defwhen ~r/^a hook of the older session arrives\z/, _, %{card: card} do
    assert json_response(tool_ends(card, @older), 200)
    :ok
  end

  defthen ~r/^the state of the newer session stays the same\z/, _, %{card: card} do
    assert StateKeeperReads.session(card) == nil

    # The newer session works, and a late end of a turn of the older one does not make it idle.
    assert json_response(prompt(card, @newer), 200)
    working = StateKeeperReads.session(card)
    assert works?(card)

    stop = %{"hook_event_name" => "Stop", "last_assistant_message" => "Done."}
    assert json_response(hook(card, "stop", @older, stop), 200)
    assert StateKeeperReads.session(card) == working
    :ok
  end

  # Conductor starts the Engineer of `card` at the first time of the test, and no hook of it came.
  defp start(card) do
    pass(0)
    BoardActions.drag_into_build(card)
    :ok = StartJobs.queued_at(card, @t0)
    pass(0)
    assert FakeAISession.running?(card)
  end

  defp prompt(card, id),
    do:
      hook(card, "user_prompt_submit", id, %{
        "hook_event_name" => "UserPromptSubmit",
        "prompt" => "You are the Engineer. <!-- from=conductor -->"
      })

  defp tool_ends(card, id, fields \\ %{}) do
    input = %{
      "hook_event_name" => "PostToolUse",
      "tool_name" => "Bash",
      "tool_input" => %{"command" => "git status"},
      "tool_response" => %{"stdout" => "clean"}
    }

    hook(card, "post_tool_use", id, Map.merge(input, fields))
  end

  # Sends one hook of the Claude Code session `id` of the Engineer of `card` to the API, as the hook script does.
  defp hook(card, name, id, input) do
    build_conn()
    |> as(LinuxUserHeader.card_user(card), TokenFiles.engineer(card))
    |> put_req_header("content-type", "application/json")
    |> post(
      "/api/hooks/#{name}?answer=claude_code",
      Jason.encode!(Map.put(input, "session_id", id))
    )
  end

  defp works?(card), do: EngineerState.state(StateKeeperReads.session(card)) == :working

  defp pass(seconds), do: StopsPass.run(at(seconds))
  defp at(seconds), do: DateTime.add(@t0, seconds)

  defp stops(card) do
    {:ok, stops} = Stops.of_card(card)
    stops
  end
end
