defmodule Conductor.Features.Conductor536Test do
  # conductor#536: each rule of the Stops has one home. One late timer gives `conductor-error` for a Command
  # that hangs and for a Card that waits on Conductor's next Command. EngineerState gives the hook state that the Rules
  # read, and a later notice of an open dialog keeps the dialog's start. The budget keys in config are the one list of
  # Causes, and one pill table gives the words of each Cause. Each Stop that CI, the Build queue or Conductor ends
  # names that ender. Before it, a permission notice 6 s after a question split one `owner-decision` Stop in two. A
  # `pull-request-unlinked` Stop never became a Delay. CI's end of a `ci-running` Stop recorded the ender "engineer".
  # Each scenario drives one Card through the test GitHost (test/support/adapters/git_host/fake.ex), the test Engineer
  # and the Clock, as the test of conductor#600 does. Step patterns end with \z, never a dollar sign: Gitea's fill
  # changes every dollar sign in test/**.
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes, and the last scenario
  # turns the TechLead on in the app's config.
  use Cabbage.Feature, async: false, file: "conductor-536.feature"

  import Conductor.BoardActions, only: [drag_into_build: 1, reconcile: 0]
  import Conductor.Test.APIRequests, only: [tech_lead_to_do: 2]
  import Phoenix.ConnTest, only: [build_conn: 0]

  alias Conductor.Adapters.Activepieces.Flow
  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.Core.Facts.Engineer
  alias Conductor.Core.Stops, as: CoreStops
  alias Conductor.FakeAISession
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.ObanUniqueJob
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.StateKeeper.Stops
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.Runtime.Storage.Stop

  @t0 ~U[2026-12-19 15:00:00Z]

  # The acting budget (config :conductor, Conductor.Core.Stops): a Command in flight, or a Card that waits on
  # Conductor's next Command, gets conductor-error past it.
  @acting_budget 600

  # The time budget of pull-request-unlinked (config :conductor, Conductor.Core.Stops, budgets:).
  @unlinked_budget 1800

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    BoardActions.start_board()
  end

  # Scenario: A Command hangs

  defgiven ~r/^a Command of the Card that Oban runs for longer than the acting budget\z/,
           _,
           %{card: card} do
    waits_on_ci(card, "failure")

    # Conductor queues an update of the branch at t0, and no step runs it: it stays in flight.
    :ok =
      ObanUniqueJob.enqueue(
        %{command: :update_branch, card: card, fingerprint: "commit-1", head: "commit-1"},
        "A test of conductor#536 runs it."
      )

    Repo.update_all(Oban.Job, set: [inserted_at: @t0])
    :ok
  end

  # Scenario: A Card waits on Conductor's next Command too long

  defgiven ~r/^a Card that no Rule names, and no Command of it for longer than the acting budget\z/,
           _,
           %{card: card} do
    # The view of the Card at a Clock Fact (`Conductor.Core.Stops.view/0`): its idle Engineer ended its turn on a green
    # pull request in Build, its walk stops at no Check that names a Cause, and its newest Command ran at t0.
    view = %{
      stage: :build,
      over: nil,
      ci: "success",
      pull: 12,
      engineer: %Engineer{
        card: card,
        session: "card-536",
        hook: "Stop",
        at: later(-60),
        text: "PR open."
      },
      green_since: nil,
      conductor_error: nil,
      stopped_at: nil,
      acted: %{command: "move_card", at: @t0}
    }

    {:ok, %{view: view}}
  end

  # The StateKeeper gives the Stops of a view to the Stop Rules, or the Poller pass runs the whole path.
  defwhen ~r/^a Clock Fact comes\z/, _, context do
    now = later(@acting_budget + 100)

    case context do
      %{view: view} -> {:ok, %{changes: CoreStops.changes(nil, view, now)}}
      _context -> StopsPass.run(now)
    end
  end

  defthen ~r/^the Card has a conductor-error Stop from the end of the acting budget\z/,
          _,
          context do
    assert %{cause: "conductor-error", began_at: began} = started(context)
    assert began == later(@acting_budget)
    :ok
  end

  # Scenario: An Engineer asks in a dialog

  defgiven ~r/^an Engineer whose newest hook opens a permission dialog\z/, _, %{card: card} do
    waits_on_ci(card, "failure")
    HookPass.send(card, "Notification", later(30), permission_prompt())
    :ok
  end

  defthen ~r/^the Card's Stop has the Cause owner-decision\z/, _, %{card: card} do
    assert %Stop{cause: "owner-decision", began_at: began} = open_stop(card)
    assert began == later(30)
    :ok
  end

  # Scenario: A permission notice follows a question of the Engineer

  defgiven ~r/^an Engineer that asks the Owner a question, with an open owner-decision Stop\z/,
           _,
           %{card: card} do
    waits_on_ci(card, "failure")
    asks(card, later(30))
    StopsPass.run(later(31))
    assert %Stop{cause: "owner-decision", began_at: began} = open_stop(card)
    assert began == later(30)
    :ok
  end

  defwhen ~r/^the Engineer's session sends a permission_prompt notice 6 s later\z/,
          _,
          %{card: card} do
    HookPass.send(card, "Notification", later(36), permission_prompt())
    StopsPass.run(later(40))
    StopsPass.run(later(200))
    :ok
  end

  defthen ~r/^the Card keeps its one owner-decision Stop, from the question\z/, _, %{card: card} do
    assert [%Stop{cause: "owner-decision", began_at: began, ended_at: nil}] =
             card |> stops() |> Enum.filter(&(&1.cause == "owner-decision"))

    assert began == later(30)
    :ok
  end

  # Scenario: CI ends the wait

  defgiven ~r/^a Card with an open ci-running Stop, and an Engineer that sent a hook after the Stop began\z/,
           _,
           %{card: card} do
    waits_on_ci(card, "pending")
    StopsPass.run(later(10))
    assert %Stop{cause: "ci-running", began_at: @t0} = open_stop(card)

    # The Engineer sends a hook that changes no state: the idle notice of Claude Code.
    HookPass.send(card, "Notification", later(60), %{
      "notification_type" => "idle_prompt",
      "message" => "Claude is waiting for your input"
    })

    :ok
  end

  defwhen ~r/^CI ends green\z/, _, %{card: card} do
    Fake.ci_passed(card)
    reconcile()
    StopsPass.run(later(120))
    :ok
  end

  defthen ~r/^the StopRecorder records the ender ci\z/, _, %{card: card} do
    assert %Stop{cause: "ci-running", ended_at: ended, ended_by: "ci"} =
             Enum.find(stops(card), &(&1.cause == "ci-running"))

    assert ended == later(120)
    :ok
  end

  # Scenario: A pull request stays unlinked

  defgiven ~r/^a Card in Build with an open pull-request-unlinked Stop\z/, _, %{card: card} do
    drag_into_build(card)

    # The Engineer opened a pull request on the Card's branch, which the Git host does not link to the Card.
    Agent.update(Fake, &put_in(&1, [card, :pull_request], unlinked(&1[card].pull_request)))
    HookPass.send(card, "Stop", @t0, %{"last_assistant_message" => "PR open."})
    reconcile()
    pass(later(10))
    assert %Stop{cause: "pull-request-unlinked", began_at: @t0} = open_stop(card)
    :ok
  end

  defwhen ~r/^30 minutes pass\z/, _, _context do
    pass(later(@unlinked_budget + 10))
    pass(later(@unlinked_budget + 120))
    :ok
  end

  # conductor#650: the TechLead ends a pull-request-unlinked Stop, so its Delay stays on the TechLead's list, and the
  # Owner gets no Delay email of it.
  defthen ~r/^Conductor saves a Delay on the TechLead's to-do list, and no Delay email goes to the Owner\z/,
          _,
          %{card: card} do
    assert %Stop{cause: "pull-request-unlinked", delayed_at: %DateTime{}} = open_stop(card)
    refute Enum.any?(Flow.alerts(card), &(&1 =~ "`pull-request-unlinked`"))
    {:ok, items} = StateKeeper.to_do(:tech_lead)

    assert [
             %{
               cause: "pull-request-unlinked",
               waits_on: "pull request not linked",
               ender: "tech-lead"
             }
           ] =
             Enum.filter(items, &(&1.card == card))

    :ok
  end

  # Scenario: The to-do list shows the words of each Cause

  defgiven ~r/^an open ci-running Stop\z/, _, %{card: card} do
    waits_on_ci(card, "pending")
    StopsPass.run(later(10))
    assert %Stop{cause: "ci-running"} = open_stop(card)
    :ok
  end

  defwhen ~r/^the TechLead reads the to-do list\z/, _, %{card: card} do
    {:ok, %{items: tech_lead_to_do(build_conn(), card)}}
  end

  defthen ~r/^the item says "waiting on CI", as before\z/, _, %{items: items} do
    assert [%{"cause" => "ci-running", "waits_on" => "waiting on CI"}] = items
    :ok
  end

  # Scenario: A Wait that the TechLead did not see

  defgiven ~r/^a Wait that no read list holds 10 minutes after it joined the TechLead's to-do list\z/,
           _,
           %{card: card} do
    # The test config starts no TechLead; this step turns it on, as conductor_275_test.exs does.
    old = Application.get_env(:conductor, :tech_lead)
    Application.put_env(:conductor, :tech_lead, true)
    on_exit(fn -> Application.put_env(:conductor, :tech_lead, old) end)
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)
    FakeAISession.start(:tech_lead, "the first prompt of the TechLead")

    # The TechLead's session stays in one turn, so no list reaches it, and nobody reads the item.
    HookPass.send(:tech_lead, "UserPromptSubmit", later(-60), %{"prompt" => "A long task."})
    waits_on_ci(card, "failure")
    pass(later(10))
    pass(later(10 + 10 * 60))
    :ok
  end

  defwhen ~r/^the Owner reads the Owner's to-do list\z/, _, %{card: card} do
    {:ok, items} = StateKeeper.to_do(:owner)
    {:ok, %{items: Enum.filter(items, &(&1.card == card))}}
  end

  defthen ~r/^the item says "not seen by the TechLead", and it is no Stop\z/,
          _,
          %{card: card, items: items} do
    assert [%{cause: "not-acknowledged", waits_on: "not seen by the TechLead"}] = items
    refute "not-acknowledged" in Enum.map(stops(card), & &1.cause)
    :ok
  end

  # The Card is in Build with a pull request whose CI is `ci`, and its Engineer ends its turn at t0: the Wait
  # `ci-failed` for a red CI, `ci-running` for a pending one. The next read of the Card comes after the hook
  # (conductor#600).
  defp waits_on_ci(card, ci) do
    drag_into_build(card)
    Fake.open_pull_request(card, "commit-1")
    Fake.set_ci(card, ci)
    HookPass.send(card, "Stop", @t0, %{"last_assistant_message" => "PR open."})
    reconcile()
  end

  # The Engineer of `card` asks the Owner a question in a dialog at `at`.
  defp asks(card, at) do
    HookPass.send(card, "PreToolUse", at, %{
      "tool_name" => "AskUserQuestion",
      "tool_input" => %{"questions" => [%{"question" => "Which lines must I change?"}]}
    })
  end

  # The hook input of a permission dialog, as test/fixtures/hooks/permission_prompt.json holds it.
  defp permission_prompt,
    do: %{
      "notification_type" => "permission_prompt",
      "message" => "Claude needs your permission to use Bash"
    }

  # An open pull request on the Card's branch that the Git host does not link to the Card (conductor#160).
  defp unlinked(nil), do: %{number: nil, head: nil, ci: nil, merged: false, unlinked: 12}
  defp unlinked(pull_request), do: %{pull_request | number: nil, unlinked: 12}

  # One Poller pass at `now`, then each Command it picked, with the recorded alert flow (conductor#207).
  defp pass(now) do
    StopsPass.run(now)
    Flow.with_flow(fn -> Oban.drain_queue(queue: :default) end)
    :ok
  end

  defp later(seconds), do: DateTime.add(@t0, seconds)

  defp stops(card) do
    {:ok, stops} = Stops.of_card(card)
    stops
  end

  # The Stop that the Stop Rules start for a view, or the open Stop that the StateKeeper recorded.
  defp started(%{changes: changes}), do: List.first(for({:start, stop} <- changes, do: stop))
  defp started(%{card: card}), do: open_stop(card)

  defp open_stop(card), do: Enum.find(stops(card), &(&1.ended_at == nil))
end
