defmodule Conductor.Features.Conductor83Test do
  # dendral/conductor#83: each Card shows what it is doing on the Board (a `Now:` label), and each Stop that passes its
  # time budget becomes one Delay, which alerts the Owner (the `Delay` label and one comment). The two to-do lists are
  # one API Query, filtered by Role.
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

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.Core.Events.WorkEnded
  alias Conductor.FakeAISession
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.EventBus
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.StateKeeper.Stops
  alias Conductor.Runtime.Storage.Stop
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
    reconcile()
    ends_turn(card, @t0, "Pushed. CI runs.")
    pass(later(@t0, 10))
    assert [%Stop{cause: "ci-running", began_at: @t0}] = stops(card)
    :ok
  end

  defwhen ~r/^the Owner opens the Card on the Board\z/, _, _context do
    pass(later(@t0, 5 * 60))
  end

  # The Gitea timeline of the Card shows when Conductor added the label; the test GitHost holds no timeline, so the
  # step checks the label and the start of the Stop that it shows.
  defthen ~r/^the Card has the label "Now: waiting on CI", and its timeline shows when it was added\z/,
          _,
          %{card: card} do
    assert "Now: waiting on CI" in Fake.labels(card)
    assert Enum.count(Fake.labels(card), &String.starts_with?(&1, "Now: ")) == 1
    assert [%Stop{began_at: @t0, ended_at: nil}] = stops(card)
    :ok
  end

  # Scenario: A Stop that passes its time budget becomes one Delay

  defgiven ~r/^a Card with an open "no-reason" Stop\z/, _, %{card: card} do
    open_no_reason(card)
  end

  defwhen ~r/^the Stop passes its 10-minute time budget\z/, _, _context do
    pass(later(@t0, 10 * 60 + 10))
  end

  defthen ~r/^Conductor saves the Delay, adds the "Delay" label and writes one comment with the Cause and the start\z/,
          _,
          %{card: card} do
    assert [%Stop{cause: "no-reason", delayed_at: delayed}] = stops(card)
    assert delayed == later(@t0, 10 * 60 + 10)
    assert "Delay" in Fake.labels(card)
    assert {:ok, [comment]} = Fake.comments(card)
    assert comment =~ "no-reason"
    assert comment =~ "2026-12-04 10:00 AM EST"
    {:ok, %{delayed: delayed}}
  end

  defthen ~r/^the next Clock Fact adds no second Delay for that Card\z/,
          _,
          %{card: card, delayed: delayed} do
    pass(later(@t0, 12 * 60))
    assert [%Stop{delayed_at: ^delayed}] = stops(card)
    assert {:ok, [_comment]} = Fake.comments(card)
    assert Enum.count(Fake.labels(card), &(&1 == "Delay")) == 1
    :ok
  end

  # Scenario: A short Stop never alerts the Owner

  defgiven ~r/^a "no-reason" Stop that ends after 30 seconds\z/, _, %{card: card} do
    open_no_reason(card)
    prompt(card, later(@t0, 30))
    pass(later(@t0, 40))
    pass(later(@t0, 15 * 60))
    assert [%Stop{cause: "no-reason", ended_at: ended}] = stops(card)
    assert ended == later(@t0, 30)
    :ok
  end

  defthen ~r/^the Card gets no "Delay" label and no comment\z/, _, %{card: card} do
    refute "Delay" in Fake.labels(card)
    refute Enum.any?(Fake.labels(card), &String.starts_with?(&1, "Now: "))
    assert Fake.comments(card) == {:ok, []}
    :ok
  end

  # Scenario: A Wait under its budget is on the TechLead's list only

  defgiven ~r/^a Card with an open "ci-failed" Stop under its budget\z/, _, %{card: card} do
    drag_into_build(card)
    Fake.open_pull_request(card, "commit-1")
    Fake.ci_failed(card)
    reconcile()
    ends_turn(card, @t0, "I read the red CI log.")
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
    open_no_reason(card)
    pass(later(@t0, 11 * 60))
    assert "Delay" in Fake.labels(card)
    assert [%Stop{delayed_at: %DateTime{}}] = stops(card)
    :ok
  end

  defwhen ~r/^Conductor starts again and the Stop ends\z/, _, %{card: card} do
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)
    reconcile()

    # The first pass after the start sees the open Delay again: ObanUniqueJob drops the repeated Commands.
    pass(later(@t0, 20 * 60))
    prompt(card, later(@t0, 21 * 60))
    pass(later(@t0, 21 * 60 + 10))
    assert [%Stop{ended_at: ended}] = stops(card)
    assert ended == later(@t0, 21 * 60)
    :ok
  end

  defthen ~r/^the "Delay" label leaves the Card\z/, _, %{card: card} do
    refute "Delay" in Fake.labels(card)
    assert {:ok, [_comment]} = Fake.comments(card)
    assert "Now: working" in Fake.labels(card)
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

  # The Card is in Build with a pull request and no CI yet, and its Engineer ends its turn at t0 with a message that
  # asks nothing: no Rule finds a Cause. With no pull request, the Engineer would wait for a person (conductor#121).
  defp open_no_reason(card) do
    drag_into_build(card)
    Fake.open_pull_request(card, "commit-1")
    Fake.set_ci(card, nil)
    reconcile()
    ends_turn(card, @t0, "Done for now.")
    pass(later(@t0, 10))
    assert [%Stop{cause: "no-reason", delayed_at: nil}] = stops(card)
    :ok
  end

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
