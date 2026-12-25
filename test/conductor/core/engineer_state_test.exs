defmodule Conductor.Core.EngineerStateTest do
  # conductor#121: the rules that give the state of an AI session from its hooks: working, idle, or asking in a dialog.
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Conductor.Core.EngineerState
  alias Conductor.Core.Facts.Engineer
  alias Conductor.Core.Facts.EngineerHook
  alias Conductor.Core.Facts.Refusal

  # conductor#524: the examples of the sender rule.
  doctest EngineerState, only: [from: 2]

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

  # conductor#536: Claude Code sends a permission notice about 6 s after an AskUserQuestion, for the same dialog.
  test "A later notice of an open dialog keeps the dialog's start" do
    ask = hook("PreToolUse", 0, tool: "AskUserQuestion", text: "Which option?")

    assert %Engineer{hook: "PreToolUse", at: @t0, text: "Which option?"} = run([ask, dialog(6)])

    assert %Engineer{hook: "Notification", at: @t0, text: "May I run Bash?"} =
             run([dialog(0), dialog(6)])

    # A permission notice after the dialog closed opens a new dialog at its own time.
    closed = run([ask, hook("PostToolUse", 3, tool: "AskUserQuestion"), dialog(6)])
    assert {closed.hook, closed.at} == {"Notification", DateTime.add(@t0, 6)}
  end

  # conductor#536: the one hook state that `Conductor.Core.Stops` reads.
  test "state/1 gives working, asking, idle, or nil before the first hook that sets a state" do
    assert EngineerState.state(nil) == nil
    assert EngineerState.state(run([hook("PreToolUse", 0, tool: "Bash")])) == nil
    assert EngineerState.state(run([hook("UserPromptSubmit", 0, from: "owner")])) == :working
    assert EngineerState.state(run([dialog(0)])) == :asking
    assert EngineerState.state(run([dialog(0), hook("PostToolUse", 5, tool: "Bash")])) == :working
    assert EngineerState.state(run([hook("Stop", 0, text: "Done.")])) == :idle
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

  # conductor#492: the Engineer's own background jobs. The PostToolUse of a Bash call in the background opens one; the
  # Stop of a turn gives the number that still run (Claude Code's `background_tasks`), so the Stop of the turn that the
  # end of a job starts closes it; the next prompt closes each job. A subagent's job counts for no state.
  describe "background jobs (conductor#492)" do
    defp job(seconds, fields \\ []),
      do: hook("PostToolUse", seconds, [tool: "Bash", background?: true] ++ fields)

    test "Zero: a session has no job, and a call in the foreground opens none" do
      assert %Engineer{jobs: 0} = run([hook("Stop", 0)])

      assert %Engineer{jobs: 0} =
               run([
                 hook("UserPromptSubmit", 0),
                 hook("PostToolUse", 1, tool: "Bash"),
                 hook("Stop", 2)
               ])
    end

    test "One: a background test run keeps the idle Engineer waiting on it" do
      waits =
        run([
          hook("UserPromptSubmit", 0, from: "tech-lead"),
          job(5),
          hook("Stop", 6, text: "The tests run.")
        ])

      assert {waits.hook, waits.jobs} == {"Stop", 1}
      assert EngineerState.between_turns?(waits)

      # The job ends: Claude Code starts a turn by itself, and its Stop lists no task that still runs.
      done = EngineerState.next(waits, hook("Stop", 300, text: "The tests pass.", jobs: 0))
      assert {done.hook, done.jobs, done.text} == {"Stop", 0, "The tests pass."}
    end

    test "Many: each job counts, a Stop gives the number that still run, and a prompt closes each one" do
      two = run([hook("UserPromptSubmit", 0, from: "owner"), job(1), job(2)])
      assert two.jobs == 2

      # A Stop with no `background_tasks` list keeps the count.
      assert EngineerState.next(two, hook("Stop", 3)).jobs == 2
      assert EngineerState.next(two, hook("Stop", 3, jobs: 1)).jobs == 1
      assert EngineerState.next(two, hook("UserPromptSubmit", 4, from: "owner")).jobs == 0
    end

    test "Boundaries: a subagent's background job counts for no state, and a job after a dialog closes it" do
      assert %Engineer{jobs: 0} = run([hook("UserPromptSubmit", 0), job(1, agent_id: "sub-1")])

      after_dialog = run([dialog(0), job(4)])
      assert {after_dialog.hook, after_dialog.jobs} == {"PostToolUse", 1}
    end
  end

  describe "a refusal of the guard (conductor#512)" do
    defp refusal(seconds),
      do:
        hook("PermissionDenied", seconds,
          tool: "Bash",
          refusal: %Refusal{
            card: @card,
            tool: "Bash",
            command: "npm install left-pad",
            reason: "[R]"
          }
        )

    defp idle_notice(seconds), do: hook("Notification", seconds, notification: "idle_prompt")

    test "Zero: a session with no refusal is stuck on none" do
      assert %Engineer{refused: nil, stuck: nil} =
               run([hook("UserPromptSubmit", 0, from: "owner")])
    end

    test "One: a refusal is the newest hook, and the state keeps its call at the time of its hook" do
      at = DateTime.to_unix(DateTime.add(@t0, 5))

      assert %Engineer{
               stuck: :newest,
               refused: %Refusal{command: "npm install left-pad", at: ^at}
             } =
               run([hook("UserPromptSubmit", 0, from: "owner"), refusal(5)])
    end

    test "Many: the end of the turn right after it and the idle notices after that end keep it" do
      assert %Engineer{stuck: :turn_ended, refused: %Refusal{}} =
               run([refusal(5), hook("Stop", 6), idle_notice(66), idle_notice(126)])
    end

    test "Boundaries: each other later hook moves past it, and a later end of a turn brings it not back" do
      for later <- [
            hook("PreToolUse", 6, tool: "Bash"),
            hook("UserPromptSubmit", 6, from: "tech-lead"),
            hook("PreToolUse", 6, tool: "Bash", agent_id: "agent-1"),
            dialog(6),
            idle_notice(6)
          ] do
        assert %Engineer{refused: nil, stuck: nil} = run([refusal(5), later, hook("Stop", 9)])
      end

      # A turn that Claude Code starts after the end of a turn moves past it too.
      assert %Engineer{refused: nil} = run([refusal(5), hook("Stop", 6), hook("Stop", 30)])
    end
  end

  # conductor#564, the rule "A StopFailure with a login error makes the session logged out until its next prompt", or
  # until a StopFailure of another error (conductor#746)
  # (guides/architecture/card-lifecycle.md, "Stop Causes"). Claude Code sends `StopFailure` with the error
  # `authentication_failed` in place of `Stop` when the login of the session fails (test/fixtures/hooks/stop_failure_login.json).
  # The hooks of the law of a lost login: the login errors, another error, a subagent's, and the hooks around them.
  @login_hooks %{
    login_failure: {"StopFailure", [error: "authentication_failed"]},
    org_failure: {"StopFailure", [error: "oauth_org_not_allowed"]},
    other_failure: {"StopFailure", [error: "rate_limit"]},
    subagent_failure: {"StopFailure", [error: "authentication_failed", agent_id: "agent-1"]},
    prompt: {"UserPromptSubmit", [from: "conductor"]},
    subagent_prompt: {"UserPromptSubmit", [from: "owner", agent_id: "agent-1"]},
    stop: {"Stop", []},
    idle_notice: {"Notification", [notification: "idle_prompt"]},
    dialog: {"Notification", [notification: "permission_prompt"]},
    tool: {"PostToolUse", [tool: "Bash"]}
  }

  # The hooks of `kinds`, one each second.
  defp login_hooks(kinds) do
    for {kind, at} <- Enum.with_index(kinds) do
      {name, fields} = @login_hooks[kind]
      hook(name, at, fields)
    end
  end

  describe "a lost login (conductor#564)" do
    defp login_failure(seconds, error \\ "authentication_failed"),
      do: hook("StopFailure", seconds, error: error, text: "Failed to authenticate.")

    test "Zero: a session with no StopFailure is not logged out" do
      refute run([hook("UserPromptSubmit", 0, from: "owner"), hook("Stop", 5)]).logged_out
    end

    test "One: a StopFailure with a login error ends the turn logged out, with the message of the session" do
      state = run([hook("UserPromptSubmit", 0, from: "conductor"), login_failure(5)])

      assert %Engineer{logged_out: true, hook: "StopFailure", text: "Failed to authenticate."} =
               state

      assert state.at == DateTime.add(@t0, 5)
      refute EngineerState.between_turns?(state)
    end

    test "Many: each hook but a prompt keeps it, and the next prompt clears it" do
      kept =
        run([
          login_failure(5),
          hook("Notification", 6, notification: "idle_prompt"),
          hook("PostToolUse", 7, tool: "Bash"),
          login_failure(8, "oauth_org_not_allowed")
        ])

      assert kept.logged_out
      refute EngineerState.next(kept, hook("UserPromptSubmit", 9, from: "conductor")).logged_out
    end

    test "Boundaries: a StopFailure of another error, and one of a subagent, log no session out" do
      for other <- [
            login_failure(5, "rate_limit"),
            login_failure(5, nil),
            hook("StopFailure", 5, error: "authentication_failed", agent_id: "agent-1")
          ] do
        refute run([hook("UserPromptSubmit", 0, from: "owner"), other]).logged_out
      end
    end

    # The law of the rule: over any order of hooks, the session is logged out exactly when a StopFailure of the main
    # agent with a login error came after its newest prompt and its newest StopFailure of another error (conductor#746).
    property "any order of hooks: logged out from a login StopFailure until the next prompt or another API error" do
      check all(kinds <- list_of(member_of(Map.keys(@login_hooks)), max_length: 10)) do
        after_prompt =
          kinds |> Enum.reverse() |> Enum.take_while(&(&1 not in [:prompt, :other_failure]))

        logged_out? = Enum.any?(after_prompt, &(&1 in [:login_failure, :org_failure]))
        state = kinds |> login_hooks() |> run()

        assert (state != nil and state.logged_out) == logged_out?, inspect(kinds)
      end
    end
  end

  # conductor#746, the rule "A StopFailure of any error ends the turn" (guides/architecture/loop-and-state.md, section
  # 3). Claude Code sends it in place of `Stop` when its API fails (test/fixtures/hooks/stop_failure_rate_limit.json).
  describe "a turn that ends on an API error (conductor#746)" do
    defp api_error(seconds, error, text \\ "API Error: 429"),
      do: hook("StopFailure", seconds, error: error, text: text)

    test "One: it ends the turn: idle, between turns, with the error and the last message" do
      state = run([hook("UserPromptSubmit", 0, from: "conductor"), api_error(5, "rate_limit")])

      assert %Engineer{hook: "StopFailure", logged_out: false} = state
      assert state.at == DateTime.add(@t0, 5)
      assert state.text == "The turn ended on the error rate_limit. API Error: 429"
      assert EngineerState.state(state) == :idle
      assert EngineerState.between_turns?(state)
      assert EngineerState.api_error?(state)
    end

    test "Boundaries: an error with no name and no message still ends the turn" do
      state = run([hook("UserPromptSubmit", 0, from: "owner"), api_error(5, nil, nil)])
      assert state.text == "The turn ended on the error unknown."
      assert EngineerState.between_turns?(state)
    end

    test "a StopFailure of a subagent changes no state" do
      working = run([hook("UserPromptSubmit", 0, from: "owner")])

      for error <- ["rate_limit", "authentication_failed", nil] do
        subagent = hook("StopFailure", 5, error: error, agent_id: "agent-1", text: "Failed.")
        assert %{EngineerState.next(working, subagent) | seq: 1} == working
      end
    end

    test "a Stop, a lost login, a prompt and no hook are no API error" do
      refute EngineerState.api_error?(nil)

      for last <- [
            hook("Stop", 9),
            hook("UserPromptSubmit", 9, from: "owner"),
            hook("StopFailure", 9, error: "authentication_failed")
          ],
          do: refute(EngineerState.api_error?(run([api_error(5, "rate_limit"), last])))
    end

    test "it moves past a refusal of the guard, and keeps the count of the background jobs" do
      job = hook("PostToolUse", 1, tool: "Bash", background?: true)

      refusal =
        hook("PermissionDenied", 2,
          refusal: %Refusal{card: @card, tool: "Bash", command: "npm i", reason: "[X]"}
        )

      assert %Engineer{refused: nil, stuck: nil, jobs: 1} =
               run([job, refusal, api_error(5, "rate_limit")])
    end

    # The law of the rule: whatever came before, the session is idle and not logged out.
    property "any order of hooks that ends on a StopFailure with no login error: idle and not logged out" do
      check all(
              kinds <- list_of(member_of(Map.keys(@login_hooks)), max_length: 10),
              error <-
                member_of(
                  ~w(rate_limit billing_error server_error max_output_tokens unknown) ++ [nil]
                )
            ) do
        state = run(login_hooks(kinds) ++ [api_error(20, error)])
        assert EngineerState.state(state) == :idle, inspect(kinds)
        assert EngineerState.between_turns?(state), inspect(kinds)
        refute state.logged_out, inspect(kinds)
      end
    end
  end

  # conductor#764, the rule "A tool call proves that a session with no state works"
  # (guides/architecture/loop-and-state.md, section 3): a Deploy can lose any hook, and the first one is the prompt.
  describe "a session whose first hook is lost (conductor#764)" do
    # The hooks between the prompt of a turn and its next tool end: none of them opens a dialog or ends the turn.
    @turn_hooks [
      {"SessionStart", []},
      {"PreToolUse", [tool: "Bash"]},
      {"PreToolUse", [tool: "Bash", agent_id: "agent-1"]},
      {"SubagentStart", [agent_id: "agent-1"]},
      {"PostToolUse", [tool: "Read"]},
      {"PostToolUse", [tool: "Read", agent_id: "agent-1"]},
      {"PostToolUse", [tool: "Bash", background?: true]}
    ]

    test "Zero: a hook that is no tool end proves nothing" do
      assert EngineerState.state(run([hook("PreToolUse", 0, tool: "Bash")])) == nil
    end

    test "One: the end of a tool call works from its time, and names no sender" do
      state = run([hook("PreToolUse", 0, tool: "Bash"), hook("PostToolUse", 3, tool: "Bash")])

      assert %Engineer{hook: "PostToolUse", from: nil, list: nil, text: nil, jobs: 0, seq: 2} =
               state

      assert state.at == DateTime.add(@t0, 3)
      assert EngineerState.state(state) == :working
      refute EngineerState.between_turns?(state)
    end

    test "Many: a later tool call keeps the start of the work, and the next prompt names its sender" do
      state = run([hook("PostToolUse", 3, tool: "Bash"), hook("PostToolUse", 9, tool: "Bash")])
      assert state.at == DateTime.add(@t0, 3)

      assert %Engineer{hook: "UserPromptSubmit", from: "owner"} =
               EngineerState.next(state, hook("UserPromptSubmit", 12, from: "owner"))
    end

    test "Boundaries: a background job counts for the main agent, never for a subagent" do
      job = [tool: "Bash", background?: true]
      assert %Engineer{hook: "PostToolUse", jobs: 1} = run([hook("PostToolUse", 0, job)])

      assert %Engineer{hook: "PostToolUse", jobs: 0} =
               run([hook("PostToolUse", 0, [agent_id: "agent-1"] ++ job)])
    end

    test "Boundaries: an idle session stays idle at a late tool end" do
      idle = run([hook("Stop", 0, text: "Done.")])

      for fields <- [[tool: "Bash"], [tool: "Bash", agent_id: "agent-1"]] do
        assert %{EngineerState.next(idle, hook("PostToolUse", 1, fields)) | seq: 1} == idle
      end
    end

    property "any turn with any one hook dropped, the prompt too: it works after the next tool end" do
      check all(
              hooks <- list_of(member_of(@turn_hooks), max_length: 10),
              dropped <- integer(0..10),
              agent <- member_of([nil, "agent-1"])
            ) do
        turn =
          for {{name, fields}, at} <-
                Enum.with_index([{"UserPromptSubmit", [from: "conductor"]} | hooks]),
              do: hook(name, at, fields)

        last = hook("PostToolUse", 20, tool: "Bash", agent_id: agent)
        state = run(List.delete_at(turn, dropped) ++ [last])
        assert EngineerState.state(state) == :working, inspect({hooks, dropped})
      end
    end
  end

  # conductor#524, the rule "One rule names the sender of a prompt" (guides/architecture/loop-and-state.md, section 3):
  # the EngineerState Sensor, the hook route of the TechLead's chat and the Measures Sensor each call `from/2`.
  describe "from/2: who sent a prompt (conductor#524)" do
    defp prompt(text), do: EngineerState.from("UserPromptSubmit", %{"prompt" => text})

    test "Zero: a hook that is no prompt has no sender, and a prompt with no text is the Owner's" do
      assert EngineerState.from("Stop", %{"last_assistant_message" => "Done."}) == nil
      assert EngineerState.from("UserPromptSubmit", %{}) == "owner"
    end

    test "One: a line that a person typed is the Owner's" do
      assert prompt("build 446") == "owner"
      assert prompt("Option 2, and say why <!-- this is mine") == "owner"
    end

    test "Many: the marker names the TechLead or Conductor; a wake-up and a line of the harness are the Engineer's" do
      wake_up =
        "test/fixtures/hooks/wake_up.json"
        |> File.read!()
        |> Jason.decode!()
        |> Map.fetch!("input")

      assert EngineerState.from(wake_up["hook_event_name"], wake_up) == "engineer"

      for {text, from} <- [
            {"Fix it. <!-- from=tech-lead -->", "tech-lead"},
            {"TODO LIST\nv1:abc\n\nAct. <!-- from=conductor -->", "conductor"},
            {"A comment. <!-- from=engineer -->", "engineer"},
            {"<command-name>/clear</command-name>", "engineer"},
            {"<local-command-stdout>ok</local-command-stdout>", "engineer"},
            {"  <system-reminder>Note.</system-reminder>", "engineer"},
            {"<bash-input>ls</bash-input>", "engineer"},
            {"<user-prompt-submit-hook>x</user-prompt-submit-hook>", "engineer"},
            {"Caveat: the messages below were generated by the user", "engineer"}
          ] do
        assert prompt(text) == from, text
      end
    end

    test "Boundaries: a marker counts anywhere in the prompt; a tag of the harness counts only at its start" do
      assert prompt("Read the Card.\n<!-- from=tech-lead -->\nThen build.") == "tech-lead"
      assert prompt("why did <task-notification> wake you?") == "owner"
      assert prompt("Caveat") == "owner"
    end
  end
end
