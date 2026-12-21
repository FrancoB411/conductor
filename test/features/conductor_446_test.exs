defmodule Conductor.Features.Conductor446Test do
  # dendral/conductor#446: Conductor types the TechLead's to-do list into the TechLead's session only when a new item
  # needs the TechLead to act. A quiet item, such as a `ci-running` Stop, stays on the list for `to_do` and the Board,
  # and reaches the Owner as a Delay once its time budget runs out.
  #
  # The steps run as the tests of conductor#275 do: the test GitHost (test/support/adapters/git_host/fake.ex), the
  # test Engineer as each Engineer's session and as the TechLead's session (test/support/fake_ai_session.ex), and one
  # Poller pass at a fixed time, then each Command that it picked.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the test turns the TechLead on in the app's config, and restarts the StateKeeper, a named process.
  use Cabbage.Feature, async: false, file: "conductor-446.feature"

  import Conductor.BoardActions, only: [drag_into_build: 1, reconcile: 0]

  alias Conductor.Adapters.Activepieces.Flow
  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.Core.Facts.Card
  alias Conductor.FakeAISession
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Test.CardText

  # Sat 2026-12-12, 2:00 PM EST: the Engineer of conductor#900 pushes and ends its turn.
  @t0 ~U[2026-12-12 19:00:00Z]
  @card "conductor#900"
  @report "Pushed commit-1. CI runs the tests, the browser tests and the code review."
  @line "- The Engineer installs the npm package `left-pad`."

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
    Fake.add_card(@card)
    drag_into_build(@card)
    {:ok, board}
  end

  # Scenario: CI runs

  defgiven ~r/^the TechLead's to-do list is empty\z/, _, _ do
    tech_lead_line("Stop", later(@t0, -60))
    pass(later(@t0, -30))
    assert tech_lead_items() == []
    assert typed() == []
    :ok
  end

  defwhen ~r/^conductor#900 gets a ci-running Stop with the Engineer's report\z/, _, _ do
    ci_running()
    pass(later(@t0, 10))
    pass(later(@t0, 20))
    :ok
  end

  defthen ~r/^Conductor types nothing into the TechLead's session\z/, _, _ do
    assert typed() == []
  end

  defthen ~r/^to_do lists the item\z/, _, _ do
    assert [item] = tech_lead_items()
    assert item.cause == "ci-running"
    assert item.text =~ @report
  end

  # Scenario: A guard refuses a call

  defwhen ~r/^conductor#900 gets a guard-refused Stop\z/, _, _ do
    :ok =
      StateKeeper.update(%Card{
        card: @card,
        body: CardText.valid(put: %{"Implementation Plan" => @line}),
        state: "open"
      })

    # The Engineer's guard refuses the call, and the refusal is the Engineer's newest hook (conductor#512).
    HookPass.send(@card, "PermissionDenied", @t0, %{
      "tool_name" => "Bash",
      "tool_input" => %{"command" => "npm install left-pad", "description" => "Install left-pad"},
      "reason" => "[Undermining Oversight]"
    })

    pass(later(@t0, 10))
    :ok
  end

  defthen ~r/^Conductor types the to-do list into the TechLead's session\z/, _, _ do
    assert [list] = typed()
    assert list =~ "NEW " <> @card <> " "
    assert list =~ "guard-refused"
  end

  # Scenario: A quiet item turns into one that needs action

  defgiven ~r/^conductor#900 waits on CI\z/, _, _ do
    tech_lead_line("Stop", later(@t0, -60))
    ci_running()
    pass(later(@t0, 10))
    assert [%{cause: "ci-running"}] = tech_lead_items()
    assert typed() == []
    :ok
  end

  defwhen ~r/^its CI turns red\z/, _, _ do
    Fake.ci_failed(@card)
    reconcile()
    pass(later(@t0, 60))
    pass(later(@t0, 70))
    :ok
  end

  defthen ~r/^Conductor types the to-do list once\z/, _, _ do
    assert [list] = typed()
    assert list =~ "NEW " <> @card <> " "
    assert list =~ "ci-failed"
  end

  # Beyond the scenarios: a quiet item waits for no read, so the Owner hears nothing of it after 10 minutes. Once its
  # time budget runs out, CI did not end it in time: it needs the TechLead, and Conductor types it (Enforced Rules: each
  # item still reaches someone before its time runs out). Since conductor#650 only the Owner's own Stops email the
  # Owner.
  test "A quiet item reaches the TechLead once its time runs out, and not before, and never emails the Owner" do
    tech_lead_line("Stop", later(@t0, -60))
    ci_running()
    pass(later(@t0, 10))
    pass(later(@t0, 11 * 60))

    assert owner_items() == []
    assert Flow.alerts(@card) == []

    pass(later(@t0, 30 * 60 + 10))

    assert owner_items() == []
    assert Flow.alerts(@card) == []
    assert [%{cause: "ci-running", delayed_at: %DateTime{}, ender: "ci"}] = tech_lead_items()
    assert [list] = typed()
    assert list =~ "NEW " <> @card <> " "
  end

  test "A quiet item that joins a list with an item that needs action types nothing new" do
    tech_lead_line("Stop", later(@t0, -60))
    other = "conductor#901"
    Fake.add_card(other)
    drag_into_build(other)

    # The Engineer asks the TechLead on its Card (conductor#650).
    Fake.post_comment(
      other,
      "Question: which lines must I change?\n\n<!-- from=engineer question -->",
      :card
    )

    HookPass.send(other, "Stop", @t0, %{"last_assistant_message" => "I asked on the Card."})
    reconcile()

    pass(later(@t0, 10))
    assert [_list] = typed()

    ci_running()
    pass(later(@t0, 20))
    pass(later(@t0, 30))
    assert [_list] = typed()
    {:ok, items} = StateKeeper.to_do(:tech_lead)
    causes = for item <- items, item.card in [@card, other], do: item.cause
    assert Enum.sort(causes) == ["ci-running", "tech-lead-decision"]
  end

  # conductor#900 has a pull request whose CI runs, and its Engineer ends its turn at t0 with its report.
  defp ci_running do
    Fake.open_pull_request(@card, "commit-1")
    Fake.set_ci(@card, "pending")
    # The Engineer ends its turn, and the next read of the Card comes after it (conductor#600).
    HookPass.send(@card, "Stop", @t0, %{"last_assistant_message" => @report})
    reconcile()
  end

  defp tech_lead_line("Stop", at),
    do: HookPass.send(:tech_lead, "Stop", at, %{"last_assistant_message" => "Done."})

  # Each text that Conductor typed into the TechLead's session, in order.
  defp typed, do: for({:tech_lead, text} <- FakeAISession.notices(), do: text)

  defp tech_lead_items do
    {:ok, items} = StateKeeper.to_do(:tech_lead)
    Enum.filter(items, &(&1.card == @card))
  end

  defp owner_items do
    {:ok, items} = StateKeeper.to_do(:owner)
    Enum.filter(items, &(&1.card == @card))
  end

  # One Poller pass at `now`, then each Command it picked, with the recorded alert flow (conductor#207).
  defp pass(now) do
    StopsPass.run(now)
    Flow.with_flow(fn -> Oban.drain_queue(queue: :default) end)
    :ok
  end

  defp later(time, seconds), do: DateTime.add(time, seconds)
end
