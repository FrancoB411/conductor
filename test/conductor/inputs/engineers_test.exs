defmodule Conductor.Inputs.Sensors.EngineersTest do
  @moduledoc """
  The Engineers Sensor reads each state line through the test Engineer, and sends one `Engineers` Fact (conductor#53).
  The Stop and UserPromptSubmit lines of test/fixtures/state_lines/ are real lines that the hooks of Claude Code 2.1.316
  wrote, with the paths replaced.
  """

  # Not async: the StateKeeper and the test Engineer are named processes.
  use Conductor.DataCase, async: false

  import ExUnit.CaptureLog, only: [capture_log: 1]

  alias Conductor.Adapters.AISession.ClaudeCode
  alias Conductor.Core.Facts.Engineer
  alias Conductor.FakeAISession
  alias Conductor.HookRunner
  alias Conductor.Inputs.Sensors.Engineers
  alias Conductor.StateKeeperReads

  setup do
    start_supervised!(FakeAISession)
    card = "conductor##{System.unique_integer([:positive])}"
    FakeAISession.start(card, "The first prompt.")
    {:ok, card: card}
  end

  defp read(card, line) do
    if line, do: FakeAISession.write_line(card, line)
    :ok = Engineers.read_all()
    assert [%Engineer{card: ^card} = engineer] = StateKeeperReads.engineers()
    engineer
  end

  defp line(input), do: Jason.encode!(%{"at" => 1_796_257_797, "input" => input})

  test "Interfaces: a real Stop line gives the hook, its time and the last message", %{card: card} do
    engineer = read(card, File.read!("test/fixtures/state_lines/stop.json"))

    assert engineer == %Engineer{
             card: card,
             session: FakeAISession.session(card),
             hook: "Stop",
             at: ~U[2026-12-03 00:29:57Z],
             text: "pong",
             from: nil
           }
  end

  test "Interfaces: a real prompt line is the Owner's", %{card: card} do
    engineer = read(card, File.read!("test/fixtures/state_lines/user_prompt_submit.json"))
    assert {engineer.hook, engineer.from, engineer.text} == {"UserPromptSubmit", "owner", nil}
  end

  test "a prompt names its sender: the TechLead, Conductor, or else the Owner", %{card: card} do
    for {prompt, from} <- [
          {"Fix it. <!-- from=tech-lead -->", "tech-lead"},
          {"CI ended red. <!-- from=conductor -->", "conductor"},
          {"Option 2.", "owner"}
        ] do
      line = line(%{"hook_event_name" => "UserPromptSubmit", "prompt" => prompt})
      assert read(card, line).from == from
    end
  end

  test "a dialog gives its question or message as the text", %{card: card} do
    ask = %{
      "hook_event_name" => "PreToolUse",
      "tool_name" => "AskUserQuestion",
      "tool_input" => %{"questions" => [%{"question" => "Which option?"}]}
    }

    assert read(card, line(ask)).text == "Which option?"

    notify = %{"hook_event_name" => "Notification", "message" => "Claude needs your permission"}
    assert read(card, line(notify)).text == "Claude needs your permission"

    # A tool ran: the line has no sender, and Conductor.Core.Stops gives the end of an asking Stop to the Owner.
    assert %Engineer{hook: "PostToolUse", from: nil} =
             read(card, line(%{"hook_event_name" => "PostToolUse", "tool_name" => "Bash"}))
  end

  # The TechLead's third review (conductor#53, comment 45584): a tool call seconds after a prompt must not hide the
  # prompt's sender from the next pass.
  @tag :tmp_dir
  test "a prompt, then a tool call in the same pass, keeps the prompt's sender", %{
    card: card,
    tmp_dir: tmp
  } do
    state = Path.join(tmp, "conductor-7.state")
    settings = Path.join(tmp, "conductor-7.settings.json")
    :ok = ClaudeCode.Settings.write_hooks(settings, state, :conductor)
    hooks = Jason.decode!(File.read!(settings))["hooks"]

    HookRunner.run(hooks, "UserPromptSubmit", %{
      "hook_event_name" => "UserPromptSubmit",
      "prompt" => "Fix item 1. <!-- from=tech-lead -->"
    })

    HookRunner.run(hooks, "PostToolUse", %{
      "hook_event_name" => "PostToolUse",
      "tool_name" => "Read"
    })

    assert %Engineer{hook: "UserPromptSubmit", from: "tech-lead"} =
             read(card, File.read!(state))
  end

  test "a prompt line with no prompt text comes from the Owner", %{card: card} do
    assert %Engineer{hook: "UserPromptSubmit", from: "owner"} =
             read(card, line(%{"hook_event_name" => "UserPromptSubmit"}))
  end

  test "a Stop line with no last message gives no text", %{card: card} do
    assert %Engineer{hook: "Stop", text: nil} = read(card, line(%{"hook_event_name" => "Stop"}))
  end

  test "Zero: a session with no line yet has no hook, and the Sensor logs it", %{card: card} do
    log = capture_log(fn -> assert read(card, nil).hook == nil end)
    assert log =~ "The Engineer #{FakeAISession.session(card)} has no state line"
  end

  test "Exceptions: a line that the Sensor cannot read gives no hook", %{card: card} do
    for bad <- [
          "not json",
          ~S({"at":"x","input":{}}),
          line(%{"hook_event_name" => "SubagentStop"})
        ] do
      log = capture_log(fn -> assert %Engineer{hook: nil, at: nil} = read(card, bad) end)
      assert log =~ "has a state line that the Engineers Sensor cannot read"
    end
  end
end
