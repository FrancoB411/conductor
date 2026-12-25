defmodule Conductor.Inputs.Sensors.EngineerStateTest do
  @moduledoc """
  The EngineerState Sensor makes an `EngineerHook` Fact of each hook input of Claude Code, and the StateKeeper records
  it (conductor#121). The inputs of test/fixtures/state_lines/ and test/fixtures/hooks/ are real inputs of Claude Code
  2.1.316, with the paths replaced.
  """

  # Not async: the StateKeeper is a named process.
  use ExUnit.Case, async: false

  alias Conductor.Core.Facts.Clock
  alias Conductor.Core.Facts.EngineerHook
  alias Conductor.Inputs.Sensors.EngineerState
  alias Conductor.Runtime.StateKeeper

  @at ~U[2026-12-07 03:00:00Z]
  @card "conductor#7"

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    :ok
  end

  # The Fact that the Sensor records for `input`, with the sample Card in place of a new Card of each call, and no
  # sequence number; nil when it records nothing.
  defp fact(input) do
    card = "conductor##{System.unique_integer([:positive])}"

    :ok = StateKeeper.update_time(%Clock{now: @at})

    case EngineerState.record(card, input) do
      {:ok, %EngineerHook{session: ^card, seq: 1} = hook} -> %{hook | session: @card, seq: nil}
      :ignored -> nil
    end
  end

  defp fixture(path), do: path |> File.read!() |> Jason.decode!()

  test "Interfaces: a real Stop gives the hook, the time of the Clock and the last message" do
    input = fixture("test/fixtures/state_lines/stop.json")["input"]

    assert fact(input) == %EngineerHook{
             session: @card,
             session_id: "464a7e4d-84db-4a6e-bbd0-3873511d833a",
             hook: "Stop",
             at: @at,
             text: "pong",
             # The real Stop lists no background task that still runs (conductor#492).
             jobs: 0
           }
  end

  test "Interfaces: a real prompt is the Owner's" do
    input = fixture("test/fixtures/state_lines/user_prompt_submit.json")["input"]
    assert %EngineerHook{hook: "UserPromptSubmit", from: "owner", text: nil} = fact(input)
  end

  test "Interfaces: a real tool of a subagent names the subagent and the tool" do
    [input] =
      for line <- File.stream!("test/fixtures/hooks/subagent_session.jsonl"),
          %{"hook_event_name" => "PostToolUse", "agent_id" => _agent} = input <- [
            Jason.decode!(line)
          ],
          do: input

    assert %EngineerHook{hook: "PostToolUse", agent_id: "ab290bf59aba92981", tool: "Bash"} =
             fact(input)
  end

  test "a prompt names its sender: the TechLead, Conductor, or else the Owner" do
    for {prompt, from} <- [
          {"Fix it. <!-- from=tech-lead -->", "tech-lead"},
          {"CI ended red. <!-- from=conductor -->", "conductor"},
          {"Option 2.", "owner"}
        ] do
      assert fact(%{"hook_event_name" => "UserPromptSubmit", "prompt" => prompt}).from == from
    end

    # A prompt with no text comes from the Owner.
    assert fact(%{"hook_event_name" => "UserPromptSubmit"}).from == "owner"
  end

  test "a dialog gives its question or its message as the text, and the type of its notice" do
    ask = %{
      "hook_event_name" => "PreToolUse",
      "tool_name" => "AskUserQuestion",
      "tool_input" => %{"questions" => [%{"question" => "Which option?"}]}
    }

    assert %EngineerHook{tool: "AskUserQuestion", text: "Which option?"} = fact(ask)

    notice = fixture("test/fixtures/hooks/permission_prompt.json")

    assert %EngineerHook{
             notification: "permission_prompt",
             text: "Claude needs your permission to use Bash"
           } = fact(notice)
  end

  test "it keeps no tool input and no tool output" do
    hook =
      fact(%{
        "hook_event_name" => "PostToolUse",
        "tool_name" => "Bash",
        "tool_input" => %{"command" => "cat secrets"},
        "tool_response" => %{"stdout" => "s3cret"}
      })

    refute inspect(hook) =~ "secrets"
    refute inspect(hook) =~ "s3cret"
  end

  test "Exceptions: an input with no hook name gives no Fact; a field of the wrong kind gives nil" do
    assert fact(%{}) == nil
    assert fact(%{"hook_event_name" => 7}) == nil

    assert %EngineerHook{text: nil, agent_id: nil} =
             fact(%{"hook_event_name" => "Stop", "last_assistant_message" => 1, "agent_id" => 2})
  end

  # conductor#492: the Sensor keeps two counts of background jobs, and no other part of the tool input. The Stop input
  # follows Claude Code's hooks reference (code.claude.com/docs/en/hooks, "Stop input": `background_tasks`).
  test "a Bash call in the background opens a job, and a Stop gives the background tasks that still run" do
    call = %{"command" => "mix test", "run_in_background" => true}

    assert %EngineerHook{hook: "PostToolUse", background?: true, jobs: nil} =
             fact(%{
               "hook_event_name" => "PostToolUse",
               "tool_name" => "Bash",
               "tool_input" => call
             })

    assert %EngineerHook{background?: false} =
             fact(%{
               "hook_event_name" => "PostToolUse",
               "tool_name" => "Bash",
               "tool_input" => %{call | "run_in_background" => false}
             })

    task = %{
      "id" => "task-001",
      "type" => "shell",
      "status" => "running",
      "command" => "mix test"
    }

    assert %EngineerHook{hook: "Stop", jobs: 1, background?: false} =
             fact(%{"hook_event_name" => "Stop", "background_tasks" => [task]})

    assert %EngineerHook{jobs: 0} = fact(%{"hook_event_name" => "Stop", "background_tasks" => []})
    assert %EngineerHook{jobs: nil} = fact(%{"hook_event_name" => "Stop"})
  end

  # conductor#564: the real input of a lost login gives its error and the message of the session.
  test "Interfaces: a real StopFailure of a lost login gives the error and the last message" do
    input = fixture("test/fixtures/hooks/stop_failure_login.json")["input"]

    assert fact(input) == %EngineerHook{
             session: @card,
             session_id: "928ab3d4-c799-4869-b163-27f4a07dd0d4",
             hook: "StopFailure",
             at: @at,
             error: "authentication_failed",
             text: "Failed to authenticate. API Error: 401 OAuth access token is invalid."
           }

    assert %EngineerHook{error: nil} = fact(%{"hook_event_name" => "Stop", "error" => "x"})
  end

  # conductor#746: the real input of a rate limit gives its error and the message of the session.
  test "Interfaces: a real StopFailure of a rate limit gives the error and the last message" do
    input = fixture("test/fixtures/hooks/stop_failure_rate_limit.json")["input"]

    assert %EngineerHook{
             hook: "StopFailure",
             error: "rate_limit",
             text: "API Error: Request rejected (429)" <> _rest
           } = fact(input)
  end
end
