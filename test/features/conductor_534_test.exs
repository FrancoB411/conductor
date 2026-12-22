defmodule Conductor.Features.Conductor534Test do
  # dendral/conductor#534: the StateKeeper records each Wait that the TechLead read by its key, in the read_to_do row of
  # the Action log, and reads the keys back after a restart. So a new Wait that joins the list during a restart no
  # longer marks the other Waits unread.
  #
  # The steps run as the tests of conductor#275 do: the test GitHost (test/support/adapters/git_host/fake.ex), the
  # test Engineer as each Engineer's session and as the TechLead's session (test/support/fake_ai_session.ex), and one
  # Poller pass at a fixed time, then each Command that it picked. Each restart restarts the StateKeeper, as a Deploy
  # does.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the test turns the TechLead on in the app's config, and restarts the StateKeeper, a named process.
  use Cabbage.Feature, async: false, file: "conductor-534.feature"

  import Conductor.BoardActions, only: [new_card_in_build: 0, reconcile: 0]

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.Core.Facts.RequiredChecks
  alias Conductor.FakeAISession
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.StateKeeper.Stops

  # Sun 2026-12-20, 10:00 AM EST.
  @t0 ~U[2026-12-20 15:00:00Z]

  # "No CI started after": 600 seconds when NO_CI_STARTED_AFTER is not set.
  @no_ci_started_after 600

  @fingerprint ~r/v1:[0-9a-f]{64}/

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    {:ok, _board} = BoardActions.start_board()

    # The test config starts no TechLead; this test turns it on, as a workstation with no TECH_LEAD has it.
    old = Application.get_env(:conductor, :tech_lead)
    Application.put_env(:conductor, :tech_lead, true)
    on_exit(fn -> Application.put_env(:conductor, :tech_lead, old) end)

    restart()
    FakeAISession.start(:tech_lead, "the first prompt of the TechLead")
    :ok
  end

  # Scenario: A restart keeps the Waits that the TechLead read

  defgiven ~r/^the TechLead read a list with 3 Waits\z/, _, _context do
    {:ok, %{read: read_list(3)}}
  end

  defgiven ~r/^a new Wait joined the list during a restart\z/, _, _context do
    {:ok, %{new: join_during_restart(1)}}
  end

  defwhen ~r/^Conductor types the list after the restart\z/, _, _context do
    pass(later(50))
    tech_lead_line("Stop", later(55))
    pass(later(60))
    :ok
  end

  defthen ~r/^the list shows NEW before the new Wait only\z/, _, %{read: read, new: new} do
    assert_new(read, new)
  end

  # Scenario: A Wait whose key no read row holds stays unread

  defgiven ~r/^the TechLead read a list with 1 Wait\z/, _, _context do
    {:ok, %{read: read_list(1)}}
  end

  defgiven ~r/^2 new Waits joined the list during a restart\z/, _, _context do
    {:ok, %{new: join_during_restart(2)}}
  end

  defthen ~r/^the list shows NEW before the 2 new Waits only\z/, _, %{read: read, new: new} do
    assert length(new) == 2
    assert_new(read, new)
  end

  # Scenario: The TechLead's turn records the key of each Wait that needs action

  defgiven ~r/^Conductor typed a list with 2 Waits that need the TechLead to act, and 1 quiet ci-running Wait\z/,
           _,
           _context do
    in_turn()
    action = for _number <- 1..2, do: red_ci(new_card_in_build(), @t0)
    quiet = ci_running(new_card_in_build())
    list = type_list()
    for card <- [quiet | action], do: assert(list =~ card <> " ")
    [fingerprint] = Regex.run(@fingerprint, list)
    {:ok, %{list: list, fingerprint: fingerprint, action: action}}
  end

  defwhen ~r/^the TechLead's turn of that list starts and ends\z/, _, %{list: list} do
    read(list)
  end

  defthen ~r/^the StateKeeper writes one read_to_do row with the list's fingerprint and the keys of the 2 Waits only\z/,
          _,
          %{fingerprint: fingerprint, action: action} do
    assert [row] = read_rows()
    assert [first | keys] = String.split(row.result, "\n")
    assert first == "read " <> fingerprint
    assert Enum.sort(keys) == Enum.sort(Enum.map(action, &key/1))
  end

  # Scenario: A quiet Wait that needs action after a restart reaches the TechLead

  defgiven ~r/^the TechLead read a list with 1 quiet ci-running Wait\z/, _, _context do
    in_turn()
    action = red_ci(new_card_in_build(), @t0)
    quiet = no_ci(new_card_in_build())
    list = type_list()
    assert list =~ quiet <> " "
    read(list)
    assert [_row] = read_rows()
    {:ok, %{read: [action], quiet: quiet}}
  end

  defgiven ~r/^Conductor restarts\z/, _, _context do
    restart()
  end

  defwhen ~r/^"No CI started after" passes for that Wait\z/, _, %{quiet: quiet} do
    # Past "No CI started after", the Stop Rules end the quiet Stop and start a new one at that time
    # (`Conductor.Core.Stops.changes/3`), so the Wait gets a new key here. test/conductor/core/to_do_reads_test.exs
    # keeps the case of a quiet Wait that needs action under the same key.
    # A restart keeps no read, so the Sensors read the Card once after the first Clock Fact, with its required checks
    # (conductor#600, conductor#533).
    pass(later(@no_ci_started_after + 5))
    reconcile()
    required_checks(quiet)
    pass(later(@no_ci_started_after + 15))
    pass(later(@no_ci_started_after + 25))

    assert %{cause: "ci-running", text: "No CI started on commit commit-1 in time" <> _} =
             open_stop(quiet)

    :ok
  end

  defthen ~r/^Conductor types the list with NEW before that Wait\z/, _, %{
    read: read,
    quiet: quiet
  } do
    assert_new(read, [quiet])
  end

  # The TechLead read a list of `count` Waits that need it to act: Conductor typed them in one list, and the TechLead's
  # turn of that list started and ended. The Cards of the Waits.
  defp read_list(count) do
    in_turn()
    cards = for _number <- 1..count, do: red_ci(new_card_in_build(), @t0)
    list = type_list()
    for card <- cards, do: assert(list =~ "NEW " <> card <> " ")
    read(list)
    assert [_row] = read_rows()
    cards
  end

  # `count` new Waits start as Conductor stops, so the TechLead's list at the first Clock Fact after the restart holds
  # them (conductor#534): the last pass before the restart saves their Stops. The TechLead is in a turn, so Conductor
  # types nothing before the restart, and types the whole list once when the turn ends. Their Cards.
  defp join_during_restart(count) do
    tech_lead_line("UserPromptSubmit", later(35), "another task")
    cards = for _number <- 1..count, do: red_ci(new_card_in_build(), later(40))
    pass(later(40))
    assert [_list] = typed()
    restart()
    cards
  end

  # The newest list typed holds each Card of `read` and `new`, and shows NEW before each Card of `new` only.
  defp assert_new(read, new) do
    list = List.last(typed())

    for card <- new, do: assert(list =~ "NEW " <> card <> " ")

    for card <- read do
      assert list =~ card <> " "
      refute list =~ "NEW " <> card <> " "
    end

    :ok
  end

  # The TechLead is in a turn while the Waits start, so Conductor types them in one list when the turn ends.
  defp in_turn, do: tech_lead_line("UserPromptSubmit", later(-60), "a task")

  # The TechLead's turn ends, and Conductor types the list. The text typed.
  defp type_list do
    pass(later(5))
    tech_lead_line("Stop", later(8))
    pass(later(10))
    assert [list] = typed()
    list
  end

  # The TechLead's turn of `list` starts and ends.
  defp read(list) do
    tech_lead_line("UserPromptSubmit", later(20), list)
    pass(later(20))
    tech_lead_line("Stop", later(30))
    pass(later(30))
    :ok
  end

  defp read_rows do
    {:ok, actions} = StateKeeper.actions_of("tech-lead")
    Enum.filter(actions, &(&1.command == "read_to_do"))
  end

  # The Card has a red pull request, and its Engineer ends its turn at `at`: the Wait `ci-failed`.
  defp red_ci(card, at) do
    Fake.open_pull_request(card, "commit-1")
    Fake.ci_failed(card)
    HookPass.send(card, "Stop", at, %{"last_assistant_message" => "I read the red CI log."})
    reconcile()
    card
  end

  # The Card's CI runs, and its Engineer ends its turn at t0: the quiet Wait `ci-running`.
  defp ci_running(card) do
    Fake.open_pull_request(card, "commit-1")
    Fake.set_ci(card, "pending")
    HookPass.send(card, "Stop", @t0, %{"last_assistant_message" => "Pushed. CI runs."})
    reconcile()
    card
  end

  # The Card's newest commit, pushed at t0, has no status for a required check, and its Engineer ends its turn at t0:
  # the quiet Wait `ci-running`, until "No CI started after" passes (conductor#516).
  defp no_ci(card) do
    Fake.open_pull_request(card, "commit-1", @t0)
    Fake.set_ci(card, nil)
    HookPass.send(card, "Stop", @t0, %{"last_assistant_message" => "Pushed commit-1."})
    reconcile()
    required_checks(card)
    card
  end

  # The required check of `card` has no status on its commit `commit-1`.
  defp required_checks(card),
    do:
      :ok =
        StateKeeper.update(%RequiredChecks{
          card: card,
          commit: "commit-1",
          required: ["PR QA / test (pull_request)"],
          reported: []
        })

  # The key of the one open Stop of `card`, as the TechLead's list names it: its Card, its Cause and its start.
  defp key(card) do
    stop = open_stop(card)
    Enum.join([card, stop.cause, DateTime.to_iso8601(stop.began_at)], " ")
  end

  defp open_stop(card) do
    {:ok, stops} = Stops.of_card(card)
    Enum.find(stops, &(&1.ended_at == nil))
  end

  # A restart of Conductor, as a Deploy makes: a new StateKeeper that reads what it saved.
  defp restart do
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)

    # The first Board read after the start: the Engineers Sensor sends no Fact before it (conductor#689).
    reconcile()
  end

  defp tech_lead_line("UserPromptSubmit", at, prompt),
    do: HookPass.send(:tech_lead, "UserPromptSubmit", at, %{"prompt" => prompt})

  defp tech_lead_line("Stop", at),
    do: HookPass.send(:tech_lead, "Stop", at, %{"last_assistant_message" => "Done."})

  # Each text that Conductor typed into the TechLead's session, in order.
  defp typed, do: for({:tech_lead, text} <- FakeAISession.notices(), do: text)

  # One Poller pass at `now`, then each Command it picked.
  defp pass(now) do
    StopsPass.run(now)
    Oban.drain_queue(queue: :default)
    :ok
  end

  defp later(seconds), do: DateTime.add(@t0, seconds)
end
