defmodule Conductor.Features.Conductor121Test do
  # dendral/conductor#121: Conductor knows from the Engineer's hooks if it is working, idle or asking, with no state
  # file (the EngineerState Sensor).
  #
  # The steps send the hook inputs of Claude Code to the API with the Card's Engineer token, as the hook script of the
  # ClaudeCode Adapter sends them. The inputs come from test/fixtures/hooks/: `subagent_session.jsonl` is one real
  # session of Claude Code 2.1.316 with a subagent, each path replaced by the path of a sample Card; `permission_prompt.json`
  # is the Notification of a permission dialog of that session. A step is the Clock: it sends the time with a Poller
  # pass (`Conductor.Inputs.StopsPass`), and the API takes the time of each hook from that last Clock Fact.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes.
  use Cabbage.Feature, async: false, file: "conductor-121.feature"

  import Conductor.BoardActions, only: [drag_into_build: 1]
  import Phoenix.ConnTest
  import Plug.Conn, only: [put_req_header: 3]

  alias Conductor.BoardActions
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.StateKeeper.Stops
  alias Conductor.Runtime.Storage.Stop
  alias Conductor.StateKeeperReads
  alias Conductor.Test.APIRequests
  alias Conductor.Test.LinuxUserHeader
  alias Conductor.Test.TokenFiles

  @endpoint ConductorWeb.Endpoint

  # Sun 2026-12-06, 10:00 PM EST.
  @t0 ~U[2026-12-07 03:00:00Z]

  @session "test/fixtures/hooks/subagent_session.jsonl"
           |> File.read!()
           |> String.split("\n", trim: true)
           |> Enum.map(&Jason.decode!/1)
  @dialog "test/fixtures/hooks/permission_prompt.json" |> File.read!() |> Jason.decode!()

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    {:ok, %{card: card}} = BoardActions.start_board()
    drag_into_build(card)
    StopsPass.run(@t0)

    engineer =
      APIRequests.as(build_conn(), LinuxUserHeader.card_user(card), TokenFiles.engineer(card))

    {:ok, %{card: card, engineer: engineer}}
  end

  # Scenario: An Engineer that asks the Owner stays asking

  defgiven ~r/^an Engineer whose session shows a question to the Owner\z/,
           _,
           %{engineer: engineer} do
    assert %{"recorded" => %{"hook" => "Notification"}} = hook(engineer, "notification", @dialog)
    :ok
  end

  defwhen ~r/^a subagent tool of the same session ends\z/, _, %{engineer: engineer} do
    subagent_tool =
      Enum.find(@session, &match?(%{"hook_event_name" => "PostToolUse", "agent_id" => _}, &1))

    assert %{"checked" => true} = hook(engineer, "post_tool_use", subagent_tool)
    StopsPass.run(later(10))
  end

  defthen ~r/^the StateKeeper still records the Engineer as asking\z/, _, %{card: card} do
    assert StateKeeperReads.session(card).hook == "Notification"
    assert [%Stop{cause: "owner-decision", ended_at: nil, text: text}] = stops(card)
    assert text == @dialog["message"]
    :ok
  end

  # Scenario: Two hooks at once lose no state

  defgiven ~r/^two hooks of one session that fire at the same time\z/, _, _context do
    prompt = Enum.find(@session, &match?(%{"hook_event_name" => "UserPromptSubmit"}, &1))
    {:ok, %{hooks: [{"user_prompt_submit", prompt}, {"notification", @dialog}]}}
  end

  defwhen ~r/^each one reports its state\z/, _, %{engineer: engineer, hooks: hooks} do
    replies =
      hooks
      |> Enum.map(fn {name, input} -> Task.async(fn -> hook(engineer, name, input) end) end)
      |> Task.await_many()

    {:ok, %{replies: Enum.map(replies, & &1["recorded"])}}
  end

  defthen ~r/^the StateKeeper records both states in order\z/,
          _,
          %{card: card, replies: replies} do
    # Each hook got its own sequence number, one after the other: none was lost, and none wrote over the other.
    assert replies |> Enum.map(& &1["seq"]) |> Enum.sort() == [1, 2]
    assert Enum.map(replies, & &1["hook"]) == ["UserPromptSubmit", "Notification"]

    # The state is that of the hook that came second.
    last = Enum.max_by(replies, & &1["seq"])
    assert %{seq: 2, hook: hook} = StateKeeperReads.session(card)
    assert hook == last["hook"]
    :ok
  end

  # Scenario: An Engineer that waits for a person in plain text is asking

  defgiven ~r/^an Engineer of a Card in Build with no pull request\z/, _, %{card: card} do
    assert StateKeeperReads.stage(card) == :build

    # The GitHost Sensor gives a `PullRequest` Fact with no number for a Card with no pull request.
    assert %{number: nil, ci: nil} = StateKeeperReads.facts(card)[:pull_request]
    :ok
  end

  defwhen ~r/^its turn ends with the text "(?<text>[^"]+)"\z/,
          %{text: text},
          %{engineer: engineer} do
    stop = Enum.find(@session, &match?(%{"hook_event_name" => "Stop"}, &1))

    # The recorded Stop lists a background subagent that still runs: an Engineer with a background job waits on it, not
    # on a person (conductor#492). This turn ends with no job.
    reply =
      hook(engineer, "stop", %{stop | "last_assistant_message" => text, "background_tasks" => []})

    assert reply == %{"checked" => true}

    # The Board Poller reads the Card after the idle hook: before that read, the Engineer may have opened a pull
    # request, so the Card waits on no person yet (conductor#542).
    :ok = BoardActions.reconcile()
    StopsPass.run(later(10))
    {:ok, %{text: text}}
  end

  # conductor#650: an idle Engineer that asks in plain text waits on the TechLead, who reads it first.
  defthen ~r/^the StateKeeper records a tech-lead-decision Stop for the Card\z/,
          _,
          %{card: card, text: text} do
    assert [%Stop{cause: "tech-lead-decision", ended_at: nil, began_at: @t0, text: ^text}] =
             stops(card)

    :ok
  end

  # Sends the hook input `input` to the hook route `name`, as the hook script does, and gives the JSON reply.
  defp hook(conn, name, input) do
    conn
    |> put_req_header("content-type", "application/json")
    |> post("/api/hooks/#{name}?answer=claude_code", Jason.encode!(input))
    |> json_response(200)
  end

  defp later(seconds), do: DateTime.add(@t0, seconds)

  defp stops(card) do
    {:ok, stops} = Stops.of_card(card)
    stops
  end
end
