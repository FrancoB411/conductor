defmodule Conductor.Core.EngineerStateTest do
  # conductor#121: the rules that give the state of an AI session from its hooks: working, idle, or asking in a dialog.
  use ExUnit.Case, async: true

  alias Conductor.Core.EngineerState
  alias Conductor.Core.Facts.Engineer
  alias Conductor.Core.Facts.EngineerHook

  @t0 ~U[2026-12-07 03:00:00Z]
  @card "conductor#7"

  defp hook(name, seconds, fields \\ []),
    do:
      struct!(
        EngineerHook,
        [session: @card, hook: name, at: DateTime.add(@t0, seconds)] ++ fields
      )

  defp run(hooks), do: Enum.reduce(hooks, nil, &EngineerState.next(&2, &1))

  defp dialog(seconds),
    do: hook("Notification", seconds, notification: "permission_prompt", text: "May I run Bash?")

  test "Zero: a session with no hook has no state, and is not between turns" do
    refute EngineerState.between_turns?(nil)
  end

  test "One: the first hook gives the state of the Card's session, with sequence number 1" do
    assert %Engineer{card: @card, session: nil, hook: "Stop", at: @t0, text: "Done.", seq: 1} =
             run([hook("Stop", 0, text: "Done.")])

    assert %Engineer{card: "tech-lead", hook: "Stop"} =
             EngineerState.next(nil, %EngineerHook{session: :tech_lead, hook: "Stop", at: @t0})
  end

  test "Many: each hook counts, also one that changes no state" do
    state =
      run([
        hook("UserPromptSubmit", 0, from: "owner"),
        hook("PreToolUse", 1, tool: "Bash"),
        hook("PostToolUse", 2, tool: "Bash")
      ])

    assert %Engineer{hook: "UserPromptSubmit", at: @t0, from: "owner", seq: 3} = state
  end

  test "a prompt works and names its sender; a Stop is idle and between turns" do
    working = run([hook("UserPromptSubmit", 0, from: "tech-lead", list: "abc")])
    assert {working.hook, working.from, working.list} == {"UserPromptSubmit", "tech-lead", "abc"}
    refute EngineerState.between_turns?(working)

    idle = EngineerState.next(working, hook("Stop", 5, text: "Done."))
    assert {idle.hook, idle.text, idle.at} == {"Stop", "Done.", DateTime.add(@t0, 5)}
    assert EngineerState.between_turns?(idle)
  end

  test "a dialog opens at a permission notice and at an AskUserQuestion of the main agent" do
    assert %Engineer{hook: "Notification", text: "May I run Bash?"} = run([dialog(0)])

    ask = hook("PreToolUse", 0, tool: "AskUserQuestion", text: "Which option?")
    assert %Engineer{hook: "PreToolUse", text: "Which option?"} = run([ask])
    refute EngineerState.between_turns?(run([ask]))
  end

  test "a subagent's tool that ends never ends the dialog of its Engineer" do
    state = run([dialog(0), hook("PostToolUse", 5, tool: "Bash", agent_id: "ab290bf59aba92981")])
    assert {state.hook, state.at, state.seq} == {"Notification", @t0, 2}
  end

  test "a subagent's AskUserQuestion opens no dialog, and its Stop ends no turn" do
    working = run([hook("UserPromptSubmit", 0, from: "owner")])
    sub = [agent_id: "a1"]

    for subagent <- [
          hook("PreToolUse", 1, [tool: "AskUserQuestion"] ++ sub),
          hook("Stop", 1, sub),
          hook("UserPromptSubmit", 1, [from: "owner"] ++ sub)
        ] do
      assert %{EngineerState.next(working, subagent) | seq: 1} == working
    end
  end

  test "a dialog closes at the main agent's next tool end or at a prompt" do
    closed = run([dialog(0), hook("PostToolUse", 9, tool: "Bash")])

    assert {closed.hook, closed.at, closed.text, closed.from} ==
             {"PostToolUse", DateTime.add(@t0, 9), nil, nil}

    answered = run([dialog(0), hook("UserPromptSubmit", 9, from: "owner")])
    assert {answered.hook, answered.from} == {"UserPromptSubmit", "owner"}
  end

  test "Boundaries: a tool end with no dialog open keeps the prompt's sender" do
    state =
      run([hook("UserPromptSubmit", 0, from: "tech-lead"), hook("PostToolUse", 3, tool: "Read")])

    assert {state.hook, state.from} == {"UserPromptSubmit", "tech-lead"}
  end

  test "a notice that is no dialog, such as an idle prompt, changes no state" do
    idle = run([hook("Stop", 0, text: "Done.")])
    after_idle = EngineerState.next(idle, hook("Notification", 60, notification: "idle_prompt"))
    assert %{after_idle | seq: 1} == idle
    assert EngineerState.between_turns?(after_idle)
  end

  test "a hook of a name that no rule knows changes no state" do
    for name <- ~w(SessionStart SubagentStop PermissionDenied) do
      assert %Engineer{hook: nil, seq: 1} = run([hook(name, 0)])
    end
  end
end
