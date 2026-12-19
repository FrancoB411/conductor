defmodule Conductor.Runtime.StateKeeper.SessionStatesTest do
  # conductor#121: the StateKeeper saves the state of each AI session from its hooks, so a restart of Conductor keeps
  # it, and the end of the session, or a session that no longer runs, removes it.
  # Not async: the StateKeeper is a named process, and a test restarts it.
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog, only: [capture_log: 1]

  alias Conductor.Core.Facts.Engineer
  alias Conductor.Core.Facts.Engineers
  alias Conductor.Core.Facts.Refusal
  alias Conductor.Core.Facts.SessionEnd
  alias Conductor.FakeAISession
  alias Conductor.Inputs.HookPass
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.StateKeeperReads
  alias Conductor.Turns

  @t0 ~U[2026-12-07 03:00:00Z]

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)

    # Each hook comes with a Poller pass, whose Engineers Fact removes the state of each session that does not run: the
    # Card's Engineer and the TechLead run.
    start_supervised!(FakeAISession)
    card = "conductor##{System.unique_integer([:positive])}"
    FakeAISession.start(card, "The first prompt.")
    FakeAISession.start(:tech_lead, "The first prompt.")
    {:ok, card: card}
  end

  defp restart do
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)
  end

  test "Zero: a session with no hook is not between turns, also after a restart", %{card: card} do
    refute Turns.between?(card)
    restart()
    refute Turns.between?(card)
    assert StateKeeperReads.session(card) == nil
  end

  # conductor#512: the state keeps the refusal of the guard that the Engineer is stuck on, and how, over a restart.
  test "a refusal that the Engineer is stuck on stays after a restart, and one that it moved past stays gone",
       %{
         card: card
       } do
    :ok =
      HookPass.send(card, "PermissionDenied", @t0, %{
        "tool_name" => "Bash",
        "tool_input" => %{
          "command" => "npm install left-pad",
          "description" => "Install left-pad"
        },
        "reason" => "[Undermining Oversight]"
      })

    restart()
    at = DateTime.to_unix(@t0)

    assert %Engineer{
             stuck: :newest,
             refused: %Refusal{
               card: ^card,
               tool: "Bash",
               command: "npm install left-pad",
               description: "Install left-pad",
               reason: "[Undermining Oversight]",
               at: ^at
             }
           } = StateKeeperReads.session(card)

    :ok =
      HookPass.send(card, "Stop", DateTime.add(@t0, 10), %{"last_assistant_message" => "Refused."})

    restart()
    assert %Engineer{stuck: :turn_ended, refused: %Refusal{}} = StateKeeperReads.session(card)

    :ok = HookPass.send(card, "UserPromptSubmit", DateTime.add(@t0, 20), %{"prompt" => "Go on."})
    restart()
    assert %Engineer{stuck: nil, refused: nil} = StateKeeperReads.session(card)
  end

  # conductor#564: a lost login stays until the next prompt, also after a restart and after a later hook.
  test "a lost login stays after a restart and a later hook, until the next prompt", %{card: card} do
    :ok =
      HookPass.send(card, "StopFailure", @t0, %{
        "error" => "authentication_failed",
        "last_assistant_message" => "Please run /login."
      })

    restart()
    assert %Engineer{logged_out: true} = StateKeeperReads.session(card)

    :ok =
      HookPass.send(card, "Notification", DateTime.add(@t0, 10), %{
        "notification_type" => "permission_prompt",
        "message" => "Claude needs your permission"
      })

    restart()
    assert %Engineer{logged_out: true} = StateKeeperReads.session(card)

    :ok = HookPass.send(card, "UserPromptSubmit", DateTime.add(@t0, 20), %{"prompt" => "Go on."})
    restart()
    assert %Engineer{logged_out: false} = StateKeeperReads.session(card)
  end

  test "an idle Engineer stays idle and between turns after a restart of Conductor", %{card: card} do
    :ok = HookPass.send(card, "UserPromptSubmit", @t0, %{"prompt" => "Go."})

    :ok =
      HookPass.send(card, "Stop", DateTime.add(@t0, 60), %{
        "last_assistant_message" => "Done."
      })

    assert Turns.between?(card)

    restart()

    assert Turns.between?(card)

    assert %Engineer{hook: "Stop", at: at, text: "Done.", seq: 2} = StateKeeperReads.session(card)
    assert at == DateTime.add(@t0, 60)
  end

  test "the TechLead's state survives a restart under its own key" do
    :ok = HookPass.send(:tech_lead, "Stop", @t0, %{})
    restart()
    assert %Engineer{card: "tech-lead", hook: "Stop"} = StateKeeperReads.session(:tech_lead)
    assert Turns.between?(:tech_lead)
  end

  test "the end of a session removes its state, also after a restart", %{card: card} do
    :ok = HookPass.send(card, "Stop", @t0, %{})

    :ok =
      StateKeeper.update(%SessionEnd{
        card: card,
        exit_code: 0,
        started_at: 1,
        ended_at: 2,
        tokens: nil
      })

    refute Turns.between?(card)
    restart()
    assert StateKeeperReads.session(card) == nil
  end

  test "an Engineers Fact removes the state of each session that no longer runs", %{card: card} do
    running = "conductor##{System.unique_integer([:positive])}"
    FakeAISession.start(running, "The first prompt.")

    for session <- [card, running, :tech_lead],
        do: :ok = HookPass.send(session, "Stop", @t0, %{})

    :ok =
      StateKeeper.update(%Engineers{
        engineers: [
          %Engineer{card: running, session: "card-" <> String.replace(running, "#", "-")}
        ],
        tech_lead: :missing
      })

    restart()

    assert StateKeeperReads.session(card) == nil
    assert StateKeeperReads.session(:tech_lead) == nil
    assert %Engineer{hook: "Stop"} = StateKeeperReads.session(running)
  end

  test "Exceptions: a table that cannot be read starts with no state, logs it, and the StateKeeper goes on",
       %{
         card: card
       } do
    :ok = HookPass.send(card, "Stop", @t0, %{})
    Repo.query!("ALTER TABLE session_states RENAME TO session_states_away")

    log = capture_log(fn -> restart() end)

    assert log =~ "could not read the states of the AI sessions"
    assert StateKeeperReads.session(card) == nil
    refute Turns.between?(card)
    Repo.query!("ALTER TABLE session_states_away RENAME TO session_states")
  end

  test "Exceptions: with no StateKeeper, no session is between turns", %{card: card} do
    :ok = HookPass.send(card, "Stop", @t0, %{})
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    refute Turns.between?(card)
    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)
    assert Turns.between?(card)
  end

  test "Many: a hook that changes only the sequence number keeps the saved state", %{card: card} do
    :ok = HookPass.send(card, "UserPromptSubmit", @t0, %{"prompt" => "Go."})

    for n <- 1..3,
        do:
          :ok =
            HookPass.send(card, "PreToolUse", DateTime.add(@t0, n), %{"tool_name" => "Bash"})

    assert %Engineer{hook: "UserPromptSubmit", seq: 4} = StateKeeperReads.session(card)
    restart()

    assert %Engineer{hook: "UserPromptSubmit", at: @t0, from: "owner"} =
             StateKeeperReads.session(card)
  end
end
