defmodule Conductor.Features.Conductor650Test do
  # dendral/conductor#650: each Stop names the one Actor who ends it (`Conductor.Core.Stops.Known.ender/2`), and only
  # that Actor hears of it. An Engineer asks the TechLead with a Card comment, never with a dialog. A Delay emails the
  # Owner only when the Owner ends its Stop; a machine's Stop past its budget goes on the TechLead's list, and a Card
  # blocked by another Card follows the blocker's own Stop.
  # The steps run as the tests of conductor#207 and conductor#446 do: the test GitHost
  # (test/support/adapters/git_host/fake.ex), the test Engineer (test/support/fake_ai_session.ex), one Poller pass at
  # a fixed time, then each Command that it picked, with the recorded alert flow. The Engineer's hooks go through the
  # real Endpoint.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes.
  use Cabbage.Feature, async: false, file: "conductor-650.feature"

  import Phoenix.ConnTest
  import Plug.Conn, only: [put_req_header: 3]
  import Conductor.BoardActions, only: [drag_into_build: 1, reconcile: 0]
  import Conductor.Test.APIRequests, only: [as: 3, clock_fact: 1]

  alias Conductor.Adapters.Activepieces.Flow
  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.FakeAISession
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.StateKeeper.Stops
  alias Conductor.Runtime.Storage.Stop
  alias Conductor.StateKeeperReads
  alias Conductor.Test.LinuxUserHeader
  alias Conductor.Test.TokenFiles

  @endpoint ConductorWeb.Endpoint

  # Mon 2026-12-21, 4:00 AM EST.
  @t0 ~U[2026-12-21 09:00:00Z]

  # The time budget of each Cause of the scenarios: 30 minutes (config :conductor, Conductor.Core.Stops, budgets:).
  @past_budget 30 * 60 + 10

  @question "Question: must the report name the merged commit, or only the Card?"

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    BoardActions.start_board()
  end

  # Scenario: An Engineer's question reaches the TechLead

  defgiven ~r/^the Engineer of a Card in Build has a question for the TechLead\z/, _, %{
    card: card
  } do
    drag_into_build(card)
    clock_fact(@t0)
    engineer = as(build_conn(), LinuxUserHeader.card_user(card), TokenFiles.engineer(card))
    {:ok, %{engineer: engineer}}
  end

  defwhen ~r/^the Engineer calls the question tool\z/, _, %{engineer: engineer} do
    reply =
      pre_tool_use(engineer, "AskUserQuestion", %{
        "questions" => [
          %{"question" => "Must the report name the merged commit?", "options" => []}
        ]
      })

    {:ok, %{reply: reply}}
  end

  defthen ~r/^the tool policy refuses the call and tells it to write the question as a Card comment and end its turn\z/,
          _,
          %{reply: reply} do
    assert %{"decision" => "deny", "rule" => "ask_with_comment", "use" => use} = reply
    assert use =~ "comment"
    assert use =~ "Question:"
    assert use =~ "end your turn"
    :ok
  end

  defthen ~r/^the Card waits on the TechLead, and the TechLead's to-do list quotes the question\z/,
          _,
          %{card: card, engineer: engineer} do
    # The Engineer writes the question as a Card comment: its hook marks it as a question of an Engineer.
    assert %{"decision" => "allow", "input" => %{"body" => body}} =
             pre_tool_use(engineer, "mcp__gitea__issue_write", %{
               "method" => "add_comment",
               "body" => @question
             })

    assert body =~ "<!-- from=engineer question -->"
    Fake.post_comment(card, body, :card)

    # It ends its turn, and the next read of the Card comes after it (conductor#600).
    HookPass.send(card, "Stop", later(@t0, 5), %{
      "last_assistant_message" => "I asked on the Card."
    })

    reconcile()
    pass(later(@t0, 10))

    assert %Stop{cause: "tech-lead-decision", text: text} = open_stop(card)
    assert text =~ "must the report name the merged commit"

    assert [%{cause: "tech-lead-decision", ender: "tech-lead", text: quoted}] =
             tech_lead_items(card)

    assert quoted =~ "must the report name the merged commit"
    assert owner_items(card) == []

    # The question is no Input of the Engineer: Conductor never tells the Engineer of its own question.
    refute Enum.any?(FakeAISession.notices(), &match?({^card, _text}, &1))
    :ok
  end

  # Scenario: A wait on CI past its budget does not email the Owner

  defgiven ~r/^a ci-running Stop past its budget\z/, _, %{card: card} do
    ci_running(card)
    :ok
  end

  defwhen ~r/^the Clock Fact comes\z/, _, _context do
    pass(later(@t0, @past_budget))
  end

  defthen ~r/^the TechLead's to-do list shows it, and no email goes to the Owner\z/, _, %{
    card: card
  } do
    assert [%Stop{cause: "ci-running", delayed_at: %DateTime{}}] = stops(card)
    assert [%{cause: "ci-running", ender: "ci"}] = tech_lead_items(card)
    assert owner_items(card) == []
    assert Flow.alerts(card) == []
    :ok
  end

  # Scenario: Two Cards blocked by one Card in Review

  defgiven ~r/^two Cards blocked by one Card in Review\z/, _, %{card: blocker} do
    Fake.move(blocker, "Review")
    Fake.open_pull_request(blocker, "commit-1")
    Fake.set_ci(blocker, "pending")

    blocked =
      for _n <- 1..2 do
        card = "conductor##{System.unique_integer([:positive])}"
        Fake.add_card(card)
        Fake.link_blocker(card, blocker)
        Fake.move(card, "Build")
        card
      end

    reconcile()
    pass(later(@t0, 10))

    for card <- blocked, do: assert([%Stop{cause: "blocked", ended_at: nil}] = stops(card))
    {:ok, %{blocked: blocked}}
  end

  defwhen ~r/^their budgets pass\z/, _, _context do
    pass(later(@t0, 10 + @past_budget))
  end

  defthen ~r/^no email goes to the Owner, and the blocker's own Stop names who acts\z/,
          _,
          %{card: blocker, blocked: blocked} do
    for card <- blocked do
      assert [%Stop{cause: "blocked", delayed_at: %DateTime{}}] = stops(card)
      assert Flow.alerts(card) == []
      assert owner_items(card) == []

      # The blocked Card waits on the blocker's own Stop: it is one quiet item, which the TechLead needs not act on.
      assert [%{cause: "blocked", ender: "blocker"}] = tech_lead_items(card)
    end

    assert [%Stop{cause: "ci-running"}] = stops(blocker)
    assert [%{cause: "ci-running", ender: "ci"}] = tech_lead_items(blocker)
    assert Flow.alerts(blocker) == []
    :ok
  end

  # Scenario: The Owner's own decision emails the Owner

  defgiven ~r/^an Irreversible Card that waits on the Owner's merge approval\z/, _, %{card: card} do
    :ok = Fake.add_label(card, "change/irreversible")
    drag_into_build(card)
    Fake.open_pull_request(card, "commit-1")
    HookPass.send(card, "Stop", @t0, %{"last_assistant_message" => "PR open."})
    Fake.ci_passed(card)
    reconcile()
    reconcile()
    assert StateKeeperReads.stage(card) == :review

    # The GitHost Sensor reads the time that Gitea stamped on the green CI (conductor#537). The test GitHost gives
    # none, so the step sends the Fact as the Gitea Adapter gives it, as the test of conductor#516 does.
    pull_request = StateKeeperReads.facts(card).pull_request
    :ok = StateKeeper.update(%{pull_request | green_at: DateTime.to_unix(@t0)})
    pass(later(@t0, 10))
    assert %Stop{cause: "owner-decision", began_at: @t0} = open_stop(card)
    :ok
  end

  defwhen ~r/^its budget passes\z/, _, _context do
    pass(later(@t0, 10 + @past_budget))
    pass(later(@t0, 70 + @past_budget))
  end

  defthen ~r/^the Owner gets one email for it\z/, _, %{card: card} do
    assert [alert] = Flow.alerts(card)
    assert alert =~ "owner-decision"
    assert alert =~ "The Owner must act."
    assert [%{cause: "owner-decision", ender: "owner"}] = owner_items(card)
    :ok
  end

  # The Card is in Build with an open pull request whose CI runs, and its Engineer ends its turn at t0.
  defp ci_running(card) do
    drag_into_build(card)
    Fake.open_pull_request(card, "commit-1")
    Fake.set_ci(card, "pending")
    # The Engineer ends its turn, and the next read of the Card comes after it (conductor#600).
    HookPass.send(card, "Stop", @t0, %{"last_assistant_message" => "Pushed. CI runs."})
    reconcile()
    pass(later(@t0, 10))
    assert [%Stop{cause: "ci-running", began_at: @t0, delayed_at: nil}] = stops(card)
  end

  # The reply of the Engineer's PreToolUse hook for a call of `tool` with `input`, through the real Endpoint.
  defp pre_tool_use(conn, tool, input) do
    conn
    |> put_req_header("content-type", "application/json")
    |> dispatch(
      @endpoint,
      :post,
      "/api/hooks/pre_tool_use",
      Jason.encode!(%{
        "hook_event_name" => "PreToolUse",
        "tool_name" => tool,
        "tool_input" => input
      })
    )
    |> json_response(200)
  end

  defp tech_lead_items(card) do
    {:ok, items} = StateKeeper.to_do(:tech_lead)
    Enum.filter(items, &(&1.card == card))
  end

  defp owner_items(card) do
    {:ok, items} = StateKeeper.to_do(:owner)
    Enum.filter(items, &(&1.card == card))
  end

  # One Poller pass at `now`, then each Command it picked, with the recorded alert flow (conductor#207).
  defp pass(now) do
    StopsPass.run(now)
    Flow.with_flow(fn -> Oban.drain_queue(queue: :default) end)
    :ok
  end

  defp open_stop(card), do: Enum.find(stops(card), &(&1.ended_at == nil))

  defp stops(card) do
    {:ok, stops} = Stops.of_card(card)
    stops
  end

  defp later(time, seconds), do: DateTime.add(time, seconds)
end
