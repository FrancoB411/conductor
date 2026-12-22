defmodule Conductor.Features.Conductor695Test do
  # dendral/conductor#695: Conductor alerts the Owner only when the Owner must act. A question of an Engineer that wrote
  # the mark `<!-- from=engineer -->` itself waits on the TechLead. A blocked Card waits on its blocker, or on the
  # TechLead when the blocker is in no column of the Board. A required check that waits for a runner waits on CI.
  # Each scenario drives the real Gitea Adapter through the Gitea twin (test/support/adapters/git_host/gitea/twin.ex),
  # and the Engineer's comment goes through its PreToolUse hook at the real Endpoint.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config, and the StateKeeper, the
  # test Engineer and the test reviewer are named processes.
  use Cabbage.Feature, async: false, file: "conductor-695.feature"

  import Phoenix.ConnTest
  import Plug.Conn, only: [put_req_header: 3]
  import Conductor.Test.APIRequests, only: [as: 3]

  alias Conductor.Adapters.Activepieces.Flow
  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.Core.Stops, as: Rules
  alias Conductor.FakeAISession
  alias Conductor.FakeReviewer
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.Sensors
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.StateKeeper.Stops
  alias Conductor.Runtime.Storage.Stop
  alias Conductor.Test.CardText
  alias Conductor.Test.LinuxUserHeader
  alias Conductor.Test.TokenFiles

  @endpoint ConductorWeb.Endpoint

  # The comment as the Engineer of Dendral-Platform#832 wrote it: its own mark, then the question.
  @comment "<!-- from=engineer -->\nQuestion: must the report list each test, or only the failed ones?"

  # A verified Fail on the first Definition of Done line of the Card's text.
  @success "- The report names the Card in its first line. Test: unit"
  @fail """
  | Row | Result | Quote | Where | Reason |
  | --- | --- | --- | --- | --- |
  | DOD 1 | Fail | The report names the Card in its first line. | lib/report.ex:2 | It names no Card. |
  | SCORE | 6 | | | The name is missing. |
  """
  @diff """
  diff --git a/lib/report.ex b/lib/report.ex
  --- a/lib/report.ex
  +++ b/lib/report.ex
  @@ -1,2 +1,3 @@
   defmodule Report do
  +  def lines(card), do: [card]
   end
  """

  @ci_file """
  name: PR QA
  on: pull_request
  jobs:
    laws:
      runs-on: ubuntu-latest
    e2e:
      runs-on: ubuntu-latest
      needs: [laws]
  """

  # Past the time budget of a `blocked` Stop, 30 minutes, and past "No CI started after", 10 minutes.
  @past_budget 30 * 60 + 10
  @past_wait 15 * 60

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    start_supervised!(FakeAISession)
    start_supervised!(FakeReviewer)
    {:ok, %{now: DateTime.utc_now(:second)}}
  end

  # Scenario: The Engineer writes the mark itself and asks a question

  defgiven ~r/^an Engineer whose code review failed\z/, _, %{now: now} do
    card = card_in_build()
    HookPass.send(card, "Stop", now, %{"last_assistant_message" => "Pushed."})
    Twin.open_pull_request(card, "c0ffee1", ["lib/report.ex"], at: now)
    Twin.diff(card, @diff)
    FakeReviewer.answer(card, @fail)
    Twin.ci(card, "success")
    for _pass <- 1..3, do: tick(card)
    assert Enum.any?(Twin.comments(card), &(&1 =~ "verdict=fail"))
    {:ok, %{card: card}}
  end

  defgiven ~r/^its comment on the Card starts with "<!-- from=engineer -->" and then "Question:"\z/,
           _,
           %{card: card} do
    # The hook gives the call back with the comment to write, or with no input when the comment stays as it is.
    reply = write_comment(card, @comment)
    assert reply["decision"] == "allow"
    Twin.comment(card, reply["input"]["body"] || @comment, "dendral-session")
    :ok
  end

  defwhen ~r/^the Engineer ends its turn\z/, _, %{card: card} do
    ended = DateTime.add(DateTime.utc_now(:second), 1)
    HookPass.send(card, "Stop", ended, %{"last_assistant_message" => "I asked on the Card."})
    tick(card)
    pass(DateTime.add(ended, 10))
    {:ok, %{ended: ended}}
  end

  defthen ~r/^the Card waits on the TechLead with the Cause "tech-lead-decision"\z/, _, %{
    card: card
  } do
    assert %Stop{cause: "tech-lead-decision", text: text} = stop = open_stop(card)
    assert text =~ "must the report list each test"
    assert ender(stop) == "tech-lead"
    :ok
  end

  # The acting budget is 10 minutes: past it, a Card that waits on no named Actor gets `conductor-error`.
  defthen ~r/^the Card never shows "conductor-error"\z/, _, %{card: card, ended: ended} do
    for minutes <- [5, 11, 40], do: pass(DateTime.add(ended, minutes * 60))
    assert %Stop{cause: "tech-lead-decision"} = open_stop(card)
    refute Enum.any?(stops(card), &(&1.cause == "conductor-error"))
    :ok
  end

  # Scenario: A Card waits on another Card

  defgiven ~r/^a Card in Draft whose blocker waits on the Owner's move\z/, _, %{now: now} do
    {:ok, blocked(now, fn _blocker -> :ok end)}
  end

  defwhen ~r/^the time budget of its "blocked" Stop passes\z/, _, %{now: now} do
    pass(DateTime.add(now, @past_budget))
  end

  defthen ~r/^Conductor sends the Owner no alert for the blocked Card\z/, _, %{card: card} do
    no_alert(card)
  end

  defthen ~r/^the Stop still names the blocker and who moves it\z/, _, context do
    stop = open_stop(context.card)
    assert stop.text =~ context.blocker
    assert stop.text =~ "it waits on the Owner"
    assert ender(stop) == "blocker"
    :ok
  end

  # Scenario: A blocker is in no column of the Board

  defgiven ~r/^a Card in Draft whose blocker is in no column of the Board\z/, _, %{now: now} do
    tech_lead_waits(DateTime.add(now, -60))
    context = blocked(now, &Twin.take_off_board/1)
    tech_lead_reads(context.card, now)
    {:ok, context}
  end

  defthen ~r/^the Stop names the TechLead as the Actor who acts\z/, _, %{card: card} do
    stop = open_stop(card)
    assert stop.text =~ "in no column of the Board"
    assert ender(stop) == "tech-lead"
    assert [%{cause: "blocked", ender: "tech-lead"}] = items(:tech_lead, card)
    :ok
  end

  defthen(~r/^Conductor sends the Owner no alert\z/, _, %{card: card}, do: no_alert(card))

  # Scenario: A CI job waits for a free runner

  defgiven ~r/^a pull request whose required check waits for a free runner\z/, _, %{now: now} do
    card = card_in_build()
    Twin.open_pull_request(card, "c0ffee1", ["lib/report.ex"], at: now)
    [repo, _number] = String.split(card, "#")
    [%{merge_base: base}] = Twin.pulls(repo)
    Twin.commit_tree(repo, base, %{".gitea/workflows/pr-qa.yml" => @ci_file})

    # Gitea posts the status `pending` ("Waiting to run") for a job that no runner took yet, as the cassette
    # test/cassettes/gitea_pull_request_pending.json holds it. The job e2e needs laws, so it has no status.
    org = Application.fetch_env!(:conductor, Gitea)[:org]
    url = "/#{org}/#{repo}/actions/runs/7/jobs/1"
    Twin.post_status(card, "PR QA / laws (pull_request)", "pending", url, at: now)

    HookPass.send(card, "Stop", now, %{"last_assistant_message" => "Pushed."})
    tick(card)
    pass(DateTime.add(now, 10))
    {:ok, %{card: card}}
  end

  defwhen ~r/^the time of "No CI started after" passes\z/, _, %{card: card, now: now} do
    tick(card)
    pass(DateTime.add(now, @past_wait))
  end

  defthen ~r/^the Card shows "waiting on CI"\z/, _, %{card: card} do
    stop = open_stop(card)
    assert Rules.words(stop.cause) == "waiting on CI"
    assert ender(stop) == "ci"
    :ok
  end

  defthen ~r/^no Stop says "No CI started"\z/, _, %{card: card} do
    for stop <- stops(card), do: refute(stop.text =~ "No CI started")
    :ok
  end

  # A Card of its own repo that the Owner moved into Build, with its Engineer.
  defp card_in_build do
    card = Twin.add_card("alerts-#{System.unique_integer([:positive])}")
    Twin.write_card(card, CardText.valid(put: %{"Success Criteria" => @success}))
    Twin.move(card, "Build")
    tick(card)
    card
  end

  # A Card that the Owner moved into Build and that its blocker holds in Draft, with its open `blocked` Stop at `now`.
  # `place` puts the blocker, a new Card in Draft, where the scenario needs it.
  defp blocked(now, place) do
    repo = "alerts-#{System.unique_integer([:positive])}"
    card = Twin.add_card(repo)
    Twin.write_card(card, CardText.valid())
    blocker = Twin.add_card(repo)
    place.(blocker)
    Twin.depend(card, blocker)
    Twin.move(card, "Build")
    tick(card)
    pass(now)
    assert %Stop{cause: "blocked", delayed_at: nil} = open_stop(card)
    %{card: card, blocker: blocker}
  end

  # The TechLead's session runs and is between turns at `at`, as on a workstation. The test config starts no TechLead.
  defp tech_lead_waits(at) do
    saved = Application.get_env(:conductor, :tech_lead)
    Application.put_env(:conductor, :tech_lead, true)
    on_exit(fn -> Application.put_env(:conductor, :tech_lead, saved) end)
    FakeAISession.start(:tech_lead, "the first prompt of the TechLead")
    HookPass.send(:tech_lead, "Stop", at, %{"last_assistant_message" => "Done."})
  end

  # Conductor typed the to-do list that names `card`, and the TechLead reads it in one turn after `now`. An item that
  # the TechLead does not read in 10 minutes goes to the Owner as `not-acknowledged` (conductor#275).
  defp tech_lead_reads(card, now) do
    lists = for {:tech_lead, text} <- FakeAISession.notices(), text =~ card, do: text
    assert [list] = lists
    HookPass.send(:tech_lead, "UserPromptSubmit", DateTime.add(now, 10), %{"prompt" => list})
    pass(DateTime.add(now, 10))

    HookPass.send(:tech_lead, "Stop", DateTime.add(now, 20), %{
      "last_assistant_message" => "Read."
    })

    pass(DateTime.add(now, 20))
  end

  # The Stop of `card` is a Delay, and the Owner gets no email and no to-do item of it.
  defp no_alert(card) do
    assert %Stop{cause: "blocked", delayed_at: %DateTime{}} = open_stop(card)
    assert Flow.alerts(card) == []
    assert items(:owner, card) == []
    :ok
  end

  # The reply of the Engineer's PreToolUse hook for its comment `body`, through the real Endpoint.
  defp write_comment(card, body) do
    build_conn()
    |> as(LinuxUserHeader.card_user(card), TokenFiles.engineer(card))
    |> put_req_header("content-type", "application/json")
    |> dispatch(
      @endpoint,
      :post,
      "/api/hooks/pre_tool_use",
      Jason.encode!(%{
        "hook_event_name" => "PreToolUse",
        "tool_name" => "mcp__gitea__issue_write",
        "tool_input" => %{"method" => "add_comment", "body" => body}
      })
    )
    |> json_response(200)
  end

  # One tick of the Poller for one Card: each Sensor reads it, and ObanUniqueJob runs each Command picked.
  defp tick(card) do
    :ok = Sensors.GitHost.read(card)
    :ok = BoardActions.read_column(card)
    Oban.drain_queue(queue: :default)
  end

  # The Stop part of one Poller pass at `now`, then each Command it picked, with the recorded alert flow.
  defp pass(now) do
    StopsPass.run(now)
    Flow.with_flow(fn -> Oban.drain_queue(queue: :default) end)
    :ok
  end

  defp items(role, card) do
    {:ok, items} = StateKeeper.to_do(role)
    Enum.filter(items, &(&1.card == card))
  end

  defp ender(stop), do: Rules.ender(%{cause: stop.cause, text: stop.text})

  defp open_stop(card), do: Enum.find(stops(card), &is_nil(&1.ended_at))

  defp stops(card) do
    {:ok, stops} = Stops.of_card(card)
    stops
  end
end
