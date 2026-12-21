defmodule Conductor.Features.Conductor83Test do
  # dendral/conductor#83: each Card shows what it is doing, and each Stop that passes its time budget becomes one Delay,
  # which alerts the Owner. The two to-do lists are one API Query, filtered by Role. Since conductor#182 the Progress
  # page shows the state of each Card (the lanes Query), and a Delay alerts the Owner with one message
  # (Conductor.Adapters.Activepieces.Flow): Conductor writes no `Now:` label, no `Delay` label and no comment.
  # Scenarios 1 to 5 run as the tests of conductor#53 do: the board reconcile on the test GitHost
  # (test/support/adapters/git_host/fake.ex), the Engineer's state line in the test Engineer (test/support/fake_ai_session.ex),
  # and one Poller pass at a fixed time, then each Command it picked. Scenario 4 reads the to-do Query through the real
  # Endpoint. Scenario 6 runs the Stop Command on the Gitea twin, so the real Gitea Adapter removes the label.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes, and the steps restart the
  # StateKeeper and name the Gitea module as the GitHost Adapter.
  use Cabbage.Feature, async: false, file: "conductor-83.feature"

  import Conductor.BoardActions, only: [drag_into_build: 1, reconcile: 0]
  import Conductor.Test.APIRequests, only: [as: 3]
  import Phoenix.ConnTest

  alias Conductor.Adapters.Activepieces.Flow
  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.Core.Events.WorkEnded
  alias Conductor.FakeAISession
  alias Conductor.Inputs.API.Queries.ToDo
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.EventBus
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.StateKeeper.Stops
  alias Conductor.Runtime.Storage.Stop
  alias Conductor.Scope
  alias Conductor.Test.ApprovalComments
  alias Conductor.Test.LinuxUserHeader
  alias Conductor.Tokens

  @endpoint ConductorWeb.Endpoint

  # Fri 2026-12-04, 10:00 AM EST: the Engineer ends its turn.
  @t0 ~U[2026-12-04 15:00:00Z]

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    {:ok, board} = BoardActions.start_board()
    {:ok, Map.put(board, :conn, build_conn())}
  end

  # Scenario: The Card shows what it is doing and for how long

  defgiven ~r/^a Card with an open "ci-running" Stop that began 5 minutes ago\z/,
           _,
           %{card: card} do
    drag_into_build(card)
    Fake.open_pull_request(card, "commit-1")
    Fake.set_ci(card, "pending")
    # The Engineer ends its turn, and the next read of the Card comes after it (conductor#600).
    ends_turn(card, @t0, "Pushed. CI runs.")
    reconcile()
    pass(later(@t0, 10))
    assert [%Stop{cause: "ci-running", began_at: @t0}] = stops(card)
    :ok
  end

  defwhen ~r/^the Owner opens the Progress page\z/, _, _context do
    pass(later(@t0, 5 * 60))
  end

  # The lanes Query is what the Progress page shows (conductor#182; test/features/conductor_182_test.exs opens the page).
  defthen ~r/^the Card shows "waiting on CI" and its 5 minutes in that state, and the Card on the Board has no label\z/,
          _,
          %{card: card} do
    assert {:ok, %{lanes: lanes}} = StateKeeper.lanes()

    assert [%{words: "waiting on CI", since: @t0, seconds: 300}] =
             for(%{card: ^card} = lane <- lanes, do: lane)

    refute Enum.any?(Fake.labels(card), &String.starts_with?(&1, "Now: "))
    assert [%Stop{began_at: @t0, ended_at: nil}] = stops(card)
    :ok
  end

  # Scenario: A Stop that passes its time budget becomes one Delay

  defgiven ~r/^a Card with an open "owner-decision" Stop\z/, _, %{card: card} do
    open_owner_decision(card)
  end

  defwhen ~r/^the Stop passes its 30-minute time budget\z/, _, _context do
    Flow.with_flow(fn -> pass(later(@t0, 30 * 60 + 10)) end)
  end

  defthen ~r/^Conductor saves the Delay and sends the Owner one alert with the Cause and the start\z/,
          _,
          %{card: card} do
    assert [%Stop{cause: "owner-decision", delayed_at: delayed}] = stops(card)
    assert delayed == later(@t0, 30 * 60 + 10)
    assert [text] = Flow.alerts(card)
    assert text =~ "owner-decision"
    assert text =~ "2026-12-04 10:00 AM EST"
    assert Fake.labels(card) == ["Building"]
    assert ApprovalComments.others_ok(Fake.comments(card)) == {:ok, []}
    {:ok, %{delayed: delayed}}
  end

  defthen ~r/^the next Clock Fact adds no second Delay for that Card\z/,
          _,
          %{card: card, delayed: delayed} do
    Flow.with_flow(fn -> pass(later(@t0, 32 * 60)) end)
    assert [%Stop{delayed_at: ^delayed}] = stops(card)
    assert [_one] = Flow.alerts(card)
    :ok
  end

  # Scenario: A short Stop never alerts the Owner

  defgiven ~r/^an "owner-decision" Stop that ends after 30 seconds\z/, _, %{card: card} do
    open_owner_decision(card)
    prompt(card, later(@t0, 30))
    pass(later(@t0, 40))
    pass(later(@t0, 35 * 60))
    assert [%Stop{cause: "owner-decision", ended_at: ended}] = stops(card)
    assert ended == later(@t0, 30)
    :ok
  end

  defthen ~r/^the Owner gets no alert, and the Card no label and no comment\z/, _, %{card: card} do
    assert [%Stop{delayed_at: nil}] = stops(card)
    assert Fake.labels(card) == ["Building"]
    assert ApprovalComments.others_ok(Fake.comments(card)) == {:ok, []}
    :ok
  end

  # Scenario: A Wait under its budget is on the TechLead's list only

  defgiven ~r/^a Card with an open "ci-failed" Stop under its budget\z/, _, %{card: card} do
    drag_into_build(card)
    Fake.open_pull_request(card, "commit-1")
    Fake.ci_failed(card)
    # The Engineer ends its turn, and the next read of the Card comes after it (conductor#600).
    ends_turn(card, @t0, "I read the red CI log.")
    reconcile()
    pass(later(@t0, 10))
    pass(later(@t0, 5 * 60))
    assert [%Stop{cause: "ci-failed", delayed_at: nil}] = stops(card)
    :ok
  end

  defwhen ~r/^the TechLead runs the to-do Query\z/, _, %{conn: conn} do
    tech_lead = as(conn, LinuxUserHeader.conductor(), Tokens.tech_lead())
    owner = as(conn, LinuxUserHeader.owner(), nil)

    {:ok,
     %{
       tech_lead_list: json_response(get(tech_lead, "/api/queries/to_do"), 200),
       owner_list: json_response(get(owner, "/api/queries/to_do"), 200)
     }}
  end

  defthen ~r/^the list shows the Card and its time left, and the Owner's list does not show it\z/,
          _,
          %{card: card, tech_lead_list: tech_lead_list, owner_list: owner_list} do
    assert %{"role" => "tech_lead", "items" => items} = tech_lead_list
    assert [item] = for(%{"card" => ^card} = item <- items, do: item)

    # The time budget of ci-failed is 15 minutes, and the Stop began 5 minutes before the last Clock Fact.
    assert %{"cause" => "ci-failed", "waits_on" => "CI failed", "time_left" => 600} = item
    assert item["since"] == DateTime.to_iso8601(@t0)

    assert %{"role" => "owner", "items" => owner_items} = owner_list
    refute Enum.any?(owner_items, &(&1["card"] == card))
    :ok
  end

  # Scenario: A Delay saved before a crash survives it

  defgiven ~r/^a Delay saved before Conductor stops\z/, _, %{card: card} do
    open_owner_decision(card)
    pass(later(@t0, 31 * 60))
    assert [%Stop{delayed_at: %DateTime{}}] = stops(card)
    assert {:ok, %{items: [%{card: ^card, cause: "owner-decision"}]}} = owner_list()
    :ok
  end

  defwhen ~r/^Conductor starts again and the Stop ends\z/, _, %{card: card} do
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)
    reconcile()

    # The first pass after the start sees the open Delay again: ObanUniqueJob drops the repeated Commands.
    pass(later(@t0, 40 * 60))
    prompt(card, later(@t0, 41 * 60))
    pass(later(@t0, 41 * 60 + 10))
    assert [%Stop{ended_at: ended}] = stops(card)
    assert ended == later(@t0, 41 * 60)
    :ok
  end

  defthen ~r/^the Delay leaves the Owner's to-do list\z/, _, %{card: card} do
    assert {:ok, %{items: items}} = owner_list()
    refute Enum.any?(items, &(&1.card == card))
    assert Fake.labels(card) == ["Building"]
    :ok
  end

  # Scenario: The Building label leaves a Card when its Engineer stops

  defgiven ~r/^a Card in Done with the label "Building" whose Engineer runs\z/, _, _context do
    BoardActions.use_git_host(Gitea)
    Twin.new_org()
    card = Twin.add_card()
    Twin.label(card, "Building")
    Twin.label(card, "status:backlog")
    Twin.move(card, "Done")
    FakeAISession.start(card, "the first prompt")
    assert FakeAISession.running?(card)
    {:ok, %{twin_card: card}}
  end

  # The StateKeeper publishes WorkEnded when the Card gets to Done (conductor#58); the CommandPicker picks the Stop
  # Command from it, and ObanUniqueJob runs it.
  defwhen ~r/^Conductor ends the Engineer\z/, _, %{twin_card: card} do
    :ok = EventBus.publish(%WorkEnded{card: card, why: :done, engineer?: true})
    Oban.drain_queue(queue: :default)
    :ok
  end

  defthen ~r/^the Card no longer has the label "Building"\z/, _, %{twin_card: card} do
    refute FakeAISession.running?(card)
    assert Twin.labels(card) == ["status:backlog"]
    :ok
  end

  # The Card is in Build, and its Engineer opens a permission dialog at t0: it waits on the Owner's approval
  # (conductor#121). Before conductor#492 these scenarios used a no-reason Stop, which no Card state gives now. Before
  # conductor#650 they used an idle Engineer with no pull request, which waits on the TechLead now.
  defp open_owner_decision(card) do
    drag_into_build(card)

    HookPass.send(card, "Notification", @t0, %{
      "notification_type" => "permission_prompt",
      "message" => "Claude needs your permission to use Bash"
    })

    # The Board Poller reads the Card after the idle hook: before that read, the Engineer may have opened a pull
    # request, so the Card waits on no person yet (conductor#542).
    reconcile()
    pass(later(@t0, 10))
    assert [%Stop{cause: "owner-decision", delayed_at: nil}] = stops(card)
    :ok
  end

  # The Owner's to-do list, as the Progress page reads it (conductor#182).
  defp owner_list, do: ToDo.run(Scope.for_account("the-owner", :owner))

  # One Poller pass at `now`, then each Command it picked.
  defp pass(now) do
    StopsPass.run(now)
    Oban.drain_queue(queue: :default)
    :ok
  end

  defp ends_turn(card, at, message),
    do: HookPass.send(card, "Stop", at, %{"last_assistant_message" => message})

  defp prompt(card, at),
    do: HookPass.send(card, "UserPromptSubmit", at, %{"prompt" => "Go on."})

  defp later(time, seconds), do: DateTime.add(time, seconds)

  defp stops(card) do
    {:ok, stops} = Stops.of_card(card)
    stops
  end
end
