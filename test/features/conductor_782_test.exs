defmodule Conductor.Features.Conductor782Test do
  # dendral/conductor#782: Conductor emails the Owner only what the Owner must do. A capacity signal past its budget
  # stays on the TechLead's list, and the Owner hears of it only when the TechLead does not read the list in time.
  # The steps run as the tests of conductor#275 and conductor#650 do: the test GitHost
  # (test/support/adapters/git_host/fake.ex), the test Engineer as the session of the Card and of the TechLead
  # (test/support/fake_ai_session.ex), one Poller pass at a fixed time, then each Command that it picked, with the
  # recorded alert flow.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the test turns the TechLead on in the app's config, and the StateKeeper is a named process.
  use Cabbage.Feature, async: false, file: "conductor-782.feature"

  import Conductor.BoardActions, only: [drag_into_build: 1, reconcile: 0]

  alias Conductor.Adapters.Activepieces.Flow
  alias Conductor.Adapters.GitHost
  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.Core.Facts.CapacityRead
  alias Conductor.FakeAISession
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.StateKeeper.Stops
  alias Conductor.StateKeeperReads

  # Sat 2026-12-26, 10:00 AM EST.
  @t0 ~U[2026-12-26 15:00:00Z]

  # The time budget of owner-decision is 30 minutes (config :conductor, Conductor.Core.Stops, budgets:).
  @past_budget 30 * 60 + 10

  setup tags do
    # `setup_sandbox/1` restarts the StateKeeper, so no list of another test is left.
    Conductor.DataCase.setup_sandbox(tags)
    {:ok, board} = BoardActions.start_board()

    old = Application.get_env(:conductor, :tech_lead)
    Application.put_env(:conductor, :tech_lead, true)
    on_exit(fn -> Application.put_env(:conductor, :tech_lead, old) end)

    FakeAISession.start(:tech_lead, "the first prompt of the TechLead")

    # The Engineers Sensor sends no Fact before the first read of the Board (conductor#649).
    reconcile()
    {:ok, board}
  end

  # Scenario: A capacity signal passes its budget

  defgiven ~r/^a capacity signal that passes its budget\z/, _, _ do
    tech_lead_line("Stop", later(-60), %{"last_assistant_message" => "Done."})
    # The Engineers Fact of a Poller pass gives the state line of the TechLead's session.
    pass(later(-30))
    full_disk()
    pass(@t0)
    :ok
  end

  defwhen ~r/^the TechLead reads the to-do list in time\z/, _, _ do
    assert [list] = typed()
    assert list =~ "server disk / at 90% of 85%"
    tech_lead_line("UserPromptSubmit", later(20), %{"prompt" => list})
    pass(later(20))
    tech_lead_line("Stop", later(30), %{"last_assistant_message" => "Done."})
    pass(later(30))
    pass(later(11 * 60))
    :ok
  end

  defthen ~r/^the TechLead's to-do list names the signal\z/, _, _ do
    assert [%{signal: "server disk /"}] = StateKeeperReads.capacity_items(:tech_lead)
    :ok
  end

  defthen ~r/^the Owner gets no email\z/, _, _ do
    assert emails() == []
    assert {:ok, []} = StateKeeper.to_do(:owner)
    :ok
  end

  # Scenario: The TechLead does not read the list

  defgiven ~r/^a capacity signal past its budget on the TechLead's to-do list\z/, _, _ do
    full_disk()
    pass(@t0)
    assert [%{signal: "server disk /"}] = StateKeeperReads.capacity_items(:tech_lead)
    :ok
  end

  defwhen ~r/^the TechLead does not read the list in time\z/, _, _ do
    pass(later(9 * 60))
    assert emails() == []
    pass(later(10 * 60))
    pass(later(20 * 60))
    :ok
  end

  defthen ~r/^the Owner gets one email that says that the TechLead does not answer\z/, _, _ do
    assert [%{"subject" => subject, "text" => text}] = emails()
    assert subject == "Conductor needs you: the TechLead does not answer"
    assert first_line(text) =~ "Look at the TechLead's session"
    assert text =~ "server disk / at 90% of 85%"
    :ok
  end

  # Scenario: A Card waits on the Owner

  defgiven ~r/^a Card that waits on a decision of the Owner past its time budget\z/,
           _,
           %{card: card} do
    waits_on_approval(card)
  end

  defwhen ~r/^Conductor alerts the Owner\z/, _, _ do
    pass(later(@past_budget))
    assert [email] = emails()
    {:ok, %{email: email}}
  end

  defthen ~r/^the first line of the email names the one act of the Owner\z/, _, %{
    card: card,
    email: email
  } do
    assert first_line(email["text"]) ==
             ~s(Approve the merge: write "merge #{card}" in the TechLead's chat.)

    assert "Conductor needs you: " <> _title = email["subject"]
    :ok
  end

  defthen ~r/^the email links to the Card\z/, _, %{card: card, email: email} do
    assert email["text"] =~ GitHost.card_link(card)
    :ok
  end

  # Scenario: The same Card still waits

  defgiven ~r/^the Owner got an email for a Card less than 24 hours ago\z/, _, %{card: card} do
    waits_on_approval(card)
    pass(later(@past_budget))
    assert [_email] = emails()
    :ok
  end

  defwhen ~r/^the Card changes and still waits on the Owner\z/, _, %{card: card} do
    # A new commit waits for its CI, so the wait on the Owner ends. Green CI starts a new Stop.
    Fake.open_pull_request(card, "commit-2")
    Fake.set_ci(card, "pending")
    HookPass.send(card, "Stop", later(3600), %{"last_assistant_message" => "One more commit."})
    reconcile()
    pass(later(3610))
    Fake.ci_passed(card)
    reconcile()
    reconcile()
    pass(later(3710))
    pass(later(3710 + @past_budget))
    :ok
  end

  defthen ~r/^the Owner gets no second email for it\z/, _, %{card: card} do
    {:ok, stops} = Stops.of_card(card)
    delays = for %{cause: "owner-decision", delayed_at: %DateTime{}} = stop <- stops, do: stop
    assert length(delays) == 2
    assert emails() == []
    :ok
  end

  # Beyond the scenarios: the Action log holds the time of the last email, so a restart sends no second one.
  test "a restart sends no second email within 6 hours, and the unread item sends one after them" do
    full_disk()
    pass(@t0)
    pass(later(600))
    assert [_email] = emails()

    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)
    reconcile()
    full_disk()

    for minutes <- [20, 40, 120], do: pass(later(minutes * 60))
    assert emails() == []
    pass(later(600 + 6 * 3600))
    assert [_email] = emails()
  end

  # An Irreversible Card with green CI waits in Build on the Owner's approval of its merge.
  defp waits_on_approval(card) do
    :ok = Fake.add_label(card, "change/irreversible")
    drag_into_build(card)
    Fake.open_pull_request(card, "commit-1")
    HookPass.send(card, "Stop", @t0, %{"last_assistant_message" => "PR open."})
    Fake.ci_passed(card)
    reconcile()
    reconcile()
    pass(later(10))
    :ok
  end

  defp full_disk do
    signal = %{id: "server disk /", kind: :disk, samples: [{DateTime.to_unix(@t0), 90.0}]}
    :ok = StateKeeper.update(%CapacityRead{signals: [signal]})
  end

  defp tech_lead_line(hook, at, input), do: HookPass.send(:tech_lead, hook, at, input)

  # Each text that Conductor typed into the TechLead's session, in order.
  defp typed, do: for({:tech_lead, text} <- FakeAISession.notices(), do: text)

  # Each email that the flow got since the last call, the oldest first.
  defp emails do
    receive do
      {:alert_flow_got, email} -> [email | emails()]
    after
      0 -> []
    end
  end

  defp first_line(text), do: text |> String.split("\n") |> hd()

  # One Poller pass at `now`, then each Command it picked, with the recorded alert flow (conductor#207).
  defp pass(now) do
    StopsPass.run(now)
    Flow.with_flow(fn -> Oban.drain_queue(queue: :default) end)
    :ok
  end

  defp later(seconds), do: DateTime.add(@t0, seconds)
end
