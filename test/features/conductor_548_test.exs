defmodule Conductor.Features.Conductor548Test do
  # dendral/conductor#548: Conductor updates from master and tests again only one green branch in each repo, the next to
  # merge. Each other green Card waits its turn, with no update and no new CI run, and shows its place in the queue.
  # Each scenario drives the real Gitea Adapter through the Gitea twin (test/support/adapters/git_host/gitea/twin.ex),
  # as the tests of conductor#49 do: the twin holds the newest commit of master of each repo, and each update of a
  # branch gives it a new commit. One Poller pass reads the column and the pull request of each Card, then gives the
  # Board order of the Build column (a `BuildOrder` Fact), as the board reconcile does, and runs each picked Command.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config, and the StateKeeper is a
  # named process.
  use Cabbage.Feature, async: false, file: "conductor-548.feature"

  import Ecto.Query, only: [from: 2]

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.Adapters.GitHost.MarkerSignature
  alias Conductor.BoardActions
  alias Conductor.Core.CodeReview.Comment
  alias Conductor.Core.Facts.BuildOrder
  alias Conductor.Core.Facts.Column
  alias Conductor.Core.Lifecycle.Checks.MasterCurrent
  alias Conductor.Core.Stops
  alias Conductor.FakeAISession
  alias Conductor.FakeReviewer
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.Sensors
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.StateKeeper.Stops, as: StopRows
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.Runtime.Storage.Stop
  alias Conductor.StateKeeperReads
  alias Conductor.Test.CardText

  # A Card whose text passes SpecValid (conductor#199).
  @text CardText.valid(
          story: """
          Feature: The Owner reads the report
            Scenario: The report names the Card
              Given a Card
              When the report runs
              Then the report holds it
          """,
          put: %{
            "Success Criteria" => "- The report names the Card in its first line. Test: unit"
          }
        )

  # A passed code review, as Conductor writes it on the Card (conductor#165).
  @passed_review %{rows: [], score: {"9", "None."}, round: 1, blocking: [], verdict: "pass"}

  # Fri 2026-12-18, 9:00 AM EST.
  @t0 ~U[2026-12-18 14:00:00Z]

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    start_supervised!(FakeAISession)
    start_supervised!(FakeReviewer)
    :ok
  end

  # Scenario: Two green Cards fall behind master

  defgiven ~r/^Cards A and B of one repo, both with green CI, A above B in the Build column\z/,
           _,
           _ do
    repo = repo("queue")
    {:ok, %{repo: repo, a: green_card(repo, "a000001"), b: green_card(repo, "b000001")}}
  end

  defwhen ~r/^another Card merges to master\z/, _, %{a: a, b: b} do
    Twin.move_master(a)
    pass([a, b])
    :ok
  end

  defthen ~r/^Conductor runs update_branch on A only\z/, _, %{a: a} do
    assert StateKeeperReads.results(a)[MasterCurrent].result == :fail
    assert [_update] = updates(a)
    assert %{head: "update-" <> _} = Twin.pull_request(a)
    :ok
  end

  defthen ~r/^B gets no update and no new CI run\z/, _, %{a: a, b: b} do
    assert updates(b) == []
    assert %{head: "b000001"} = Twin.pull_request(b)

    # The next passes keep B in its place while CI runs on A's new commit.
    pass([a, b])
    pass([a, b])
    assert updates(b) == []
    assert %{head: "b000001"} = Twin.pull_request(b)
    :ok
  end

  # Scenario: The next Card merges

  defgiven ~r/^Conductor updated A, and B waits behind it\z/, _, _ do
    repo = repo("queue")
    a = green_card(repo, "a000001")
    b = green_card(repo, "b000001")
    Twin.move_master(a)
    pass([a, b])
    assert [_update] = updates(a)
    assert updates(b) == []
    {:ok, %{a: a, b: b}}
  end

  defwhen ~r/^A merges to master\z/, _, %{a: a} do
    Twin.ci(a, "success")
    Twin.owner_merges(a)
    # The merge of A is a new commit on master.
    Twin.move_master(a)
    :ok
  end

  defthen ~r/^Conductor runs update_branch on B within one Poller pass\z/, _, %{a: a, b: b} do
    pass([a, b])
    assert [_update] = updates(b)
    assert %{head: "update-" <> _} = Twin.pull_request(b)
    :ok
  end

  # Scenario: The Card in its turn fails

  defwhen ~r/^CI fails on A's new commit\z/, _, %{a: a} do
    Twin.ci(a, "failure")
    :ok
  end

  defthen ~r/^A goes to its Engineer, and Conductor runs update_branch on B\z/,
          _,
          %{a: a, b: b} do
    pass([a, b])
    # The Engineer of A gets the prompt of a red CI on the new commit of A.
    %{head: head} = Twin.pull_request(a)
    assert {a, head} in FakeAISession.prompts()
    assert [_update] = updates(b)
    assert %{head: "update-" <> _} = Twin.pull_request(b)
    :ok
  end

  # Scenario: Two repos

  defgiven ~r/^a green Card behind master in conductor and one in Dendral-Platform\z/, _, _ do
    conductor = green_card(repo("conductor"), "c000001")
    platform = green_card(repo("Dendral-Platform"), "d000001")
    Twin.move_master(conductor)
    Twin.move_master(platform)
    {:ok, %{conductor: conductor, platform: platform}}
  end

  defwhen ~r/^the queue picks the next Cards\z/, _, %{conductor: conductor, platform: platform} do
    pass([conductor, platform])
    :ok
  end

  defthen ~r/^each repo gets one update_branch\z/, _, %{conductor: conductor, platform: platform} do
    assert [_update] = updates(conductor)
    assert [_update] = updates(platform)
    :ok
  end

  # Scenario: A waiting Card shows its place

  defgiven ~r/^B waits behind A and one other Card of its repo\z/, _, _ do
    repo = repo("queue")
    a = green_card(repo, "a000001")
    other = green_card(repo, "e000001")
    b = green_card(repo, "b000001")
    Twin.move_master(a)
    pass([a, other, b])
    assert [_update] = updates(a)
    assert updates(other) == [] and updates(b) == []

    # B's Engineer ended its turn: only the queue keeps B waiting.
    HookPass.send(b, "Stop", @t0, %{"last_assistant_message" => "Done."})
    {:ok, %{a: a, b: b, other: other}}
  end

  defwhen ~r/^a Clock Fact comes\z/, _, %{a: a, b: b, other: other} do
    pass([a, other, b])
    StopsPass.run(DateTime.add(@t0, 60))
    :ok
  end

  defthen ~r/^B's state pill shows "Queued", its Stop text says "2 ahead in the queue", and it is no Delay\z/,
          _,
          %{b: b} do
    assert [%Stop{cause: "merge-waiting", text: "2 ahead in the queue", ended_at: nil} = stop] =
             stops(b)

    assert Stops.pill(stop.cause) == {"Queued", :machine}
    assert Stops.time_left(stop, DateTime.add(@t0, 24 * 3600)) == nil

    # A day later the Stop is still no Delay.
    StopsPass.run(DateTime.add(@t0, 24 * 3600))
    assert [%Stop{cause: "merge-waiting", delayed_at: nil}] = stops(b)
    :ok
  end

  # A repo of its own for each scenario, so the Cards of other tests on the Gitea twin take no turn.
  defp repo(name), do: "#{name}-#{System.unique_integer([:positive])}"

  # A reversible Card of `repo` with @text, which the Owner moved into Build, and whose open pull request at `head` has
  # green CI and a passed code review: the review runs before the branch update (conductor#630). No pass read it yet: a
  # green branch with the newest master would go to Review and merge at its first pass, so each scenario moves master
  # first.
  defp green_card(repo, head) do
    card = Twin.add_card(repo)
    Twin.write_card(card, @text)
    Twin.move(card, "Build")
    Twin.open_pull_request(card, head, ["lib/report.ex"])
    Twin.ci(card, "success")

    :ok =
      Gitea.add_comment(
        card,
        MarkerSignature.sign(card, Comment.text(@passed_review, head, "v1:inputs"))
      )

    card
  end

  # One Poller pass over `cards`, the Build column in this order: each Sensor reads each Card, the board reconcile gives
  # the Board order, and ObanUniqueJob runs each Command picked.
  defp pass(cards) do
    for card <- cards do
      {:ok, column} = Gitea.column(card)
      :ok = StateKeeper.update(%Column{card: card, column: column})
      :ok = Sensors.GitHost.read(card)
    end

    :ok = StateKeeper.update(%BuildOrder{order: cards})
    Oban.drain_queue(queue: :default)
    :ok
  end

  # The update_branch jobs of `card`.
  defp updates(card),
    do:
      Repo.all(
        from(job in Oban.Job,
          where: fragment("json_extract(?, '$.card')", job.args) == ^card,
          where: fragment("json_extract(?, '$.command')", job.args) == "update_branch"
        )
      )

  defp stops(card) do
    {:ok, stops} = StopRows.of_card(card)
    stops
  end
end
