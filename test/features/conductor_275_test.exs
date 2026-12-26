defmodule Conductor.Features.Conductor275Test do
  # dendral/conductor#275: Conductor types the TechLead's whole to-do list into the TechLead's session each time it
  # changes, between turns, and records the list as read when the TechLead's turn of it starts and ends. An item that no
  # read list holds 10 minutes after it joined the TechLead's list reaches the Owner, and a Delay names who must act.
  #
  # The steps run as the tests of conductor#83 do: the test GitHost (test/support/adapters/git_host/fake.ex), the
  # test Engineer as each Engineer's session and as the TechLead's session (test/support/fake_ai_session.ex), and one
  # Poller pass at a fixed time, then each Command that it picked.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the test turns the TechLead on in the app's config, and restarts the StateKeeper, a named process.
  use Cabbage.Feature, async: false, file: "conductor-275.feature"

  import Conductor.BoardActions, only: [drag_into_build: 1, new_card_in_build: 0, reconcile: 0]
  import ExUnit.CaptureLog, only: [capture_log: 1]

  alias Conductor.Adapters.Activepieces.Flow
  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.Core.Stops, as: CoreStops
  alias Conductor.FakeAISession
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.EventBus
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.StateKeeper.ActionTable
  alias Conductor.Runtime.StateKeeper.Stops
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.Runtime.Storage.Stop

  # Sat 2026-12-05, 3:00 PM EST: an Engineer ends its turn on red CI.
  @t0 ~U[2026-12-05 20:00:00Z]

  @fingerprint ~r/v1:[0-9a-f]{64}/

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    {:ok, board} = BoardActions.start_board()

    # The test config starts no TechLead; this test turns it on, as a workstation with no TECH_LEAD has it.
    old = Application.get_env(:conductor, :tech_lead)
    Application.put_env(:conductor, :tech_lead, true)
    on_exit(fn -> Application.put_env(:conductor, :tech_lead, old) end)

    # Each scenario starts with a new StateKeeper, as after a start of Conductor: it has typed no list yet.
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)

    FakeAISession.start(:tech_lead, "the first prompt of the TechLead")
    {:ok, board}
  end

  # Scenario: A changed list is typed into the TechLead's session between turns

  defgiven ~r/^the TechLead's session is between turns and its to-do list holds one item\z/,
           _,
           %{card: card} do
    tech_lead_line("Stop", later(@t0, -60))
    red_ci(card)
    pass(later(@t0, 10))
    assert [list] = typed()

    # The TechLead reads the list in its next turn.
    tech_lead_line("UserPromptSubmit", later(@t0, 20), list)
    pass(later(@t0, 20))
    tech_lead_line("Stop", later(@t0, 30))
    pass(later(@t0, 30))
    assert [_list] = typed()
    :ok
  end

  defwhen ~r/^an Engineer asks the TechLead a question on its Card\z/, _, _ do
    other = new_card_in_build()
    asks_on_card(other, later(@t0, 40))
    pass(later(@t0, 50))
    {:ok, %{other: other}}
  end

  defthen ~r/^Conductor types one message with both items, the list's fingerprint and the ask to act\z/,
          _,
          %{card: card, other: other} do
    assert [_first, list] = typed()
    assert list =~ card
    assert list =~ other
    assert list =~ @fingerprint
    assert list =~ "Act on each new item that needs you."
    {:ok, %{list: list}}
  end

  defthen ~r/^the new item is marked new\z/, _, %{card: card, other: other, list: list} do
    assert list =~ "NEW " <> other <> " "
    refute list =~ "NEW " <> card <> " "
  end

  # Scenario: The list waits for the end of the TechLead's turn

  defgiven ~r/^the TechLead's session is in a turn\z/, _, _ do
    tech_lead_line("UserPromptSubmit", @t0, "The Owner asks the TechLead a question.")
    :ok
  end

  defwhen ~r/^the TechLead's to-do list changes\z/, _, %{card: card} do
    red_ci(card)
    pass(later(@t0, 10))
    pass(later(@t0, 20))
    :ok
  end

  defthen ~r/^Conductor types nothing until the turn ends\z/, _, %{card: card} do
    assert typed() == []

    tech_lead_line("Stop", later(@t0, 60))
    pass(later(@t0, 70))
    assert [list] = typed()
    assert list =~ card
  end

  # Scenario: The TechLead's turn records the list as read

  defgiven ~r/^Conductor typed a list with 2 Waits that need the TechLead to act, and 1 quiet ci-running Wait\z/,
           _,
           %{card: card} do
    # The TechLead is in a turn while the 3 Waits start, so Conductor types them in one list when the turn ends.
    tech_lead_line("UserPromptSubmit", later(@t0, -60), "a task")
    red_ci(card)
    dialog = new_card_in_build()
    asks_on_card(dialog, @t0)
    quiet = new_card_in_build()
    ci_running(quiet)
    pass(later(@t0, 5))
    tech_lead_line("Stop", later(@t0, 8))
    pass(later(@t0, 10))
    assert [list] = typed()
    assert list =~ dialog
    assert list =~ quiet <> " "
    [fingerprint] = Regex.run(@fingerprint, list)
    {:ok, %{list: list, fingerprint: fingerprint, dialog: dialog, quiet: quiet}}
  end

  defwhen ~r/^the state line shows the turn of that list start and end\z/, _, %{list: list} do
    tech_lead_line("UserPromptSubmit", later(@t0, 20), list)
    pass(later(@t0, 20))
    tech_lead_line("Stop", later(@t0, 40))
    pass(later(@t0, 45))
    :ok
  end

  defthen ~r/^Conductor records the list's fingerprint and the key of each Wait that needs action as read, with the time\z/,
          _,
          %{fingerprint: fingerprint, card: card, dialog: dialog} do
    {:ok, actions} = StateKeeper.actions_of("tech-lead")
    assert [read] = Enum.filter(actions, &(&1.command == "read_to_do"))

    # The first line holds the list's fingerprint, then one line holds the key of each Wait that needs action
    # (conductor#534): the quiet ci-running Wait has no line.
    assert [first | keys] = String.split(read.result, "\n")
    assert first == "read " <> fingerprint
    assert Enum.sort(keys) == Enum.sort([key(card), key(dialog)])
    # The time of the read is the time of the Stop of the TechLead's turn.
    assert read.at == later(@t0, 40)
  end

  defthen ~r/^the next list no longer marks its items new\z/, _, %{card: card, dialog: dialog} do
    other = new_card_in_build()
    asks_on_card(other, later(@t0, 50))
    pass(later(@t0, 60))
    assert [_first, list] = typed()
    assert list =~ card <> " "
    refute list =~ "NEW " <> card <> " "
    refute list =~ "NEW " <> dialog <> " "
    assert list =~ "NEW " <> other <> " "
  end

  # Scenario: An item nobody reads reaches the Owner

  defgiven ~r/^Conductor typed a list with a new item\z/, _, %{card: card} do
    tech_lead_line("Stop", later(@t0, -60))
    red_ci(card)
    pass(later(@t0, 10))
    assert [list] = typed()
    assert list =~ "NEW " <> card <> " "
    :ok
  end

  defwhen ~r/^10 minutes pass and no read list holds the item\z/, _, _ do
    pass(later(@t0, 5 * 60))
    pass(later(@t0, 10 + 10 * 60))
    :ok
  end

  defthen ~r/^the Owner's list has a not-acknowledged item for it\z/, _, %{card: card} do
    {:ok, items} = StateKeeper.to_do(:owner)
    assert [item] = Enum.filter(items, &(&1.card == card))
    assert item.cause == "not-acknowledged"

    # The Wait itself stays under its budget: the item is on the Owner's list because nobody read it.
    assert [%Stop{cause: "ci-failed", delayed_at: nil}] = stops(card)
  end

  defthen ~r/^its Delay alert says "The TechLead did not see this"\z/, _, %{card: card} do
    assert [comment] = delay_comments(card)
    assert comment =~ "The TechLead did not see this"
    assert comment =~ "Look at the TechLead's session"
    refute "Delay" in Fake.labels(card)

    # The next pass alerts the Owner no second time.
    pass(later(@t0, 12 * 60))
    assert [_comment] = delay_comments(card)
  end

  # Scenario: A Delay that the TechLead can end names the TechLead

  defgiven ~r/^a Card whose conductor-error Stop passes its time budget\z/, _, %{card: card} do
    drag_into_build(card)

    # A Command of the Card fails once, and Oban runs it again later: the Card has a conductor-error Stop.
    Fake.fail_comment_once(card, :gitea_down)

    EventBus.hand(
      %{command: :report_change, card: card, fingerprint: "275", text: "A change."},
      %{role: :owner}
    )

    Oban.drain_queue(queue: :default)
    pass(@t0)
    assert [%Stop{cause: "conductor-error"}] = stops(card)
    :ok
  end

  defwhen ~r/^Conductor saves the Delay\z/, _, %{card: card} do
    pass(later(@t0, 30 * 60 + 10))
    assert [%Stop{cause: "conductor-error", delayed_at: %DateTime{}}] = stops(card)
    :ok
  end

  # conductor#650: the TechLead ends a conductor-error Stop, so its Delay stays on the TechLead's list, and no Delay
  # email of it goes to the Owner. The Owner hears of it only when the TechLead does not see it in time.
  defthen ~r/^its alert says "The TechLead must act, or Conductor has a bug", and it stays on the TechLead's list with no email to the Owner\z/,
          _,
          %{card: card} do
    assert [stop] = stops(card)
    comment = CoreStops.alert(Map.from_struct(stop))
    assert comment =~ "The TechLead must act, or Conductor has a bug."
    refute comment =~ "The Owner must act"
    refute Enum.any?(delay_comments(card), &(&1 =~ "`conductor-error`"))
    {:ok, items} = StateKeeper.to_do(:tech_lead)

    assert [%{cause: "conductor-error", ender: "tech-lead"}] =
             Enum.filter(items, &(&1.card == card))
  end

  # Beyond the scenarios: the 10 minutes start when the item joins the TechLead's list, so the Owner hears of it also
  # when Conductor never typed it (conductor#275, code review round 1).
  test "A TechLead stuck in a turn types nothing, and the Owner hears of the item after 10 minutes",
       %{card: card} do
    tech_lead_line("UserPromptSubmit", later(@t0, -60), "a long task")
    red_ci(card)
    pass(later(@t0, 10))
    pass(later(@t0, 10 + 10 * 60))

    assert typed() == []
    {:ok, items} = StateKeeper.to_do(:owner)
    assert [%{cause: "not-acknowledged"}] = Enum.filter(items, &(&1.card == card))
    assert [comment] = delay_comments(card)
    assert comment =~ "The TechLead did not see this"
  end

  test "After a restart, a list that the TechLead read stays read", %{card: card} do
    tech_lead_line("Stop", later(@t0, -60))
    red_ci(card)
    pass(later(@t0, 10))
    assert [list] = typed()
    tech_lead_line("UserPromptSubmit", later(@t0, 20), list)
    pass(later(@t0, 20))
    tech_lead_line("Stop", later(@t0, 30))
    pass(later(@t0, 30))

    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)
    pass(later(@t0, 40))
    pass(later(@t0, 40 + 10 * 60))

    assert [_list] = typed()
    {:ok, items} = StateKeeper.to_do(:owner)
    assert Enum.filter(items, &(&1.card == card)) == []
    assert delay_comments(card) == []
  end

  # conductor#534: a read_to_do row written before conductor#534 holds the fingerprint only, and no key.
  test "After a restart, a read row of the old form marks no Wait read and logs no error", %{
    card: card
  } do
    tech_lead_line("Stop", later(@t0, -60))
    red_ci(card)
    pass(later(@t0, 10))
    assert [list] = typed()
    [fingerprint] = Regex.run(@fingerprint, list)

    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)

    :ok =
      ActionTable.write(
        %{
          card: "tech-lead",
          command: "read_to_do",
          reason: "An old read.",
          result: "read " <> fingerprint
        },
        later(@t0, 30)
      )

    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)
    log = capture_log(fn -> pass(later(@t0, 40)) end)

    refute log =~ "[error]"

    # The Wait counts as unread: 10 minutes after the restart, it reaches the Owner.
    pass(later(@t0, 40 + 10 * 60))
    {:ok, items} = StateKeeper.to_do(:owner)
    assert [%{cause: "not-acknowledged"}] = Enum.filter(items, &(&1.card == card))
  end

  test "After a restart, a failed read of the Action log is tried again at the next Clock Fact",
       %{
         card: card
       } do
    tech_lead_line("Stop", later(@t0, -60))
    red_ci(card)
    pass(later(@t0, 10))
    assert [list] = typed()
    tech_lead_line("UserPromptSubmit", later(@t0, 20), list)
    pass(later(@t0, 20))
    tech_lead_line("Stop", later(@t0, 30))
    pass(later(@t0, 30))

    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, keeper} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)
    Repo.query!("ALTER TABLE actions RENAME TO actions_away")

    log = capture_log(fn -> StopsPass.run(later(@t0, 40)) end)

    assert log =~ "The StateKeeper could not read the Action log of tech-lead"
    assert Process.whereis(StateKeeper) == keeper

    Repo.query!("ALTER TABLE actions_away RENAME TO actions")
    pass(later(@t0, 50))
    pass(later(@t0, 50 + 10 * 60))

    assert delay_comments(card) == []
  end

  # The Card is in Build with a red pull request, and its Engineer ends its turn at t0: the Wait `ci-failed`.
  defp red_ci(card) do
    drag_into_build(card)
    Fake.open_pull_request(card, "commit-1")
    Fake.ci_failed(card)

    # The Engineer ends its turn, and the next read of the Card comes after it (conductor#600).
    HookPass.send(card, "Stop", @t0, %{"last_assistant_message" => "I read the red CI log."})
    reconcile()
  end

  # The Card is in Build with a pull request whose CI runs, and its Engineer ends its turn at t0: the quiet Wait
  # `ci-running`.
  defp ci_running(card) do
    Fake.open_pull_request(card, "commit-1")
    Fake.set_ci(card, "pending")
    reconcile()
    HookPass.send(card, "Stop", @t0, %{"last_assistant_message" => "Pushed. CI runs."})
  end

  # The key of the one Stop of `card`, as the TechLead's list names it: its Card, its Cause and its start.
  defp key(card) do
    assert [stop] = stops(card)
    Enum.join([card, stop.cause, DateTime.to_iso8601(stop.began_at)], " ")
  end

  # The Engineer of `card` asks the TechLead a question on its Card at `at`, and ends its turn: the Wait
  # `tech-lead-decision` (conductor#650). An Engineer's question dialog is refused since conductor#650.
  defp asks_on_card(card, at) do
    Fake.post_comment(
      card,
      "Question: which lines must I change?\n\n<!-- from=engineer question -->",
      :card
    )

    HookPass.send(card, "Stop", at, %{"last_assistant_message" => "I asked on the Card."})
    reconcile()
  end

  # The state line of the TechLead's session: `prompt` is the text that started a turn.
  defp tech_lead_line("UserPromptSubmit", at, prompt),
    do: HookPass.send(:tech_lead, "UserPromptSubmit", at, %{"prompt" => prompt})

  defp tech_lead_line("Stop", at),
    do: HookPass.send(:tech_lead, "Stop", at, %{"last_assistant_message" => "Done."})

  # Each text that Conductor typed into the TechLead's session, in order.
  defp typed, do: for({:tech_lead, text} <- FakeAISession.notices(), do: text)

  # One Poller pass at `now`, then each Command it picked, with the recorded alert flow (conductor#207).
  defp pass(now) do
    StopsPass.run(now)
    Flow.with_flow(fn -> Oban.drain_queue(queue: :default) end)
    :ok
  end

  defp later(time, seconds), do: DateTime.add(time, seconds)

  # The text of each Delay alert of `card`: since conductor#182 a Delay writes no comment on the Card, and the Owner
  # gets its text as one message.
  defp delay_comments(card), do: Flow.alerts(card)

  defp stops(card) do
    {:ok, stops} = Stops.of_card(card)
    stops
  end
end
