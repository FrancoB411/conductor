defmodule Conductor.Features.Conductor777Test do
  # dendral/conductor#777: a green, reviewed Card merges with no second CI run when master changed other files, and the
  # CI of master tests the merge after it. The first three scenarios drive the real Gitea Adapter through the Gitea twin
  # (test/support/adapters/git_host/gitea/twin.ex), as the tests of conductor#548 do. The last one has a Deploy home of
  # its own (test/support/deploy_world.ex), as the tests of conductor#40 do.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps change the app's config, and the StateKeeper and the check of Deploy are named processes.
  use Cabbage.Feature, async: false, file: "conductor-777.feature"

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.Adapters.GitHost.MarkerSignature
  alias Conductor.BoardActions
  alias Conductor.Core.CodeReview.Comment
  alias Conductor.Core.Facts.MasterCI
  alias Conductor.DeployWorld
  alias Conductor.FakeAISession
  alias Conductor.FakeReviewer
  alias Conductor.Inputs.CardPass
  alias Conductor.Inputs.Sensors
  alias Conductor.Runtime.CommandJobs
  alias Conductor.Runtime.Deploy
  alias Conductor.Runtime.Deploy.Check
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Test.APIRequests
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

  @head "a000001"

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    start_supervised!(FakeAISession)
    start_supervised!(FakeReviewer)

    # A repo of its own for each scenario, with the setting on.
    repo = "early-#{System.unique_integer([:positive])}"
    old = Application.fetch_env!(:conductor, :merge_without_second_ci)
    Application.put_env(:conductor, :merge_without_second_ci, [repo])

    on_exit(fn ->
      Application.put_env(:conductor, :merge_without_second_ci, old)
      for name <- [repo, "conductor"], do: forget(name)
    end)

    # Each run of a Command goes into the action log, which needs the time.
    APIRequests.clock_fact(~U[2026-12-26 20:00:00Z])
    {:ok, %{repo: repo}}
  end

  # Scenario: Master changed other files

  defgiven ~r/^a green, reviewed Card whose branch lacks one commit of master\z/, _, %{repo: repo} do
    {:ok, %{card: green_card(repo)}}
  end

  defgiven ~r/^that commit shares no code file with the branch\z/, _, %{repo: repo, card: card} do
    # Both changed the same guide: text is no code file.
    Twin.move_master(card, files: ["lib/other.ex", "guides/report.md"])
    Twin.master_ci(repo, "test", "success")
    :ok
  end

  defwhen ~r/^it is the Card's turn to merge\z/, _, %{card: card} do
    CardPass.run(card)
    CardPass.run(card)
    :ok
  end

  defthen ~r/^Conductor merges the Card with no second CI run\z/, _, %{repo: repo, card: card} do
    # The merge took the commit that CI checked, and no update gave the branch a new one.
    assert %{merged: true, head: @head} = Twin.pull_request(card)
    assert CommandJobs.of(card, "update_branch") == []

    assert reasons(card, "merge_pull_request") == [
             "Merged the pull request at #{@head} with no second CI run: it shares no code file with the new part " <>
               "of master, up to #{Twin.master(repo)}."
           ]

    :ok
  end

  defthen ~r/^the full CI starts on the new master commit\z/, _, _context do
    # Gitea starts PR QA at each push to master, and a merge is a push. A newer commit of master ends the older run.
    workflow = YamlElixir.read_from_file!(".gitea/workflows/pr-qa.yml")
    assert workflow["on"]["push"] == %{"branches" => ["master"]}
    assert workflow["concurrency"]["cancel-in-progress"] == true
    assert workflow["concurrency"]["group"] =~ "gitea.event_name"
    :ok
  end

  # Scenario: Master changed the same file

  defgiven ~r/^that commit changed a code file that the branch also changed\z/, _, %{
    repo: repo,
    card: card
  } do
    Twin.move_master(card, files: ["lib/other.ex", "lib/report.ex"])
    Twin.master_ci(repo, "test", "success")
    :ok
  end

  defthen ~r/^Conductor updates the branch, and CI runs before the merge\z/, _, %{card: card} do
    assert [_update] = CommandJobs.of(card, "update_branch")
    assert %{merged: false, head: "update-" <> _} = Twin.pull_request(card)
    assert CommandJobs.of(card, "merge_pull_request") == []

    # The merge comes after the CI of the new commit.
    Twin.ci(card, "success")
    for _pass <- 1..3, do: CardPass.run(card)
    assert %{merged: true, head: "update-" <> _ = head} = Twin.pull_request(card)

    assert reasons(card, "merge_pull_request") == [
             "Merged the pull request at #{head}: its CI run passed with the newest master."
           ]

    :ok
  end

  # Scenario: Master is red

  defgiven ~r/^the CI of the newest master commit failed\z/, _, %{repo: repo} do
    card = green_card(repo)
    [first, second] = for _card <- 1..2, do: Twin.add_card(repo)
    Twin.move_master(card)
    Twin.master_ci(repo, "test", "success")

    # A newer commit cancelled the CI of the merge of the first Card.
    Twin.move_master(card, from: first)
    Twin.master_ci(repo, "test", "failure", description: "Canceled after 22s")
    Twin.move_master(card, from: second)
    Twin.master_ci(repo, "test", "failure", description: "Failing after 9m")
    {:ok, %{card: card, merged: [second, first]}}
  end

  defwhen ~r/^the next green Card waits to merge\z/, _, %{card: card} do
    CardPass.run(card)
    CardPass.run(card)
    :ok
  end

  defthen ~r/^Conductor merges no Card without a second CI run\z/, _, %{card: card} do
    assert CommandJobs.of(card, "merge_pull_request") == []
    assert [_update] = CommandJobs.of(card, "update_branch")
    assert %{merged: false} = Twin.pull_request(card)
    :ok
  end

  defthen ~r/^the TechLead's to-do list names the failed job and each Card that merged since the last green master\z/,
          _,
          %{repo: repo, merged: merged} do
    # The repo of Conductor itself has no commit of master in this org.
    _read = Sensors.MasterCI.read()
    {:ok, items} = StateKeeper.to_do(:tech_lead)

    assert [%{commit: commit, failed: ["PR QA / test (push)"], merged: ^merged} = item] =
             for(%{cause: "master-red"} = item <- items, do: item)

    assert commit == Twin.master(repo)
    assert item.waits_on =~ "PR QA / test (push)"
    for card <- merged, do: assert(item.waits_on =~ card)

    {:ok, owner} = StateKeeper.to_do(:owner)
    assert for(%{cause: "master-red"} = item <- owner, do: item) == []
    :ok
  end

  # Scenario: Conductor deploys itself

  defgiven ~r/^a master commit whose CI still runs\z/, _, _context do
    tmp = Path.join(System.tmp_dir!(), "conductor-777-#{System.unique_integer([:positive])}")
    File.mkdir_p!(tmp)
    on_exit(fn -> File.rm_rf!(tmp) end)

    world = DeployWorld.home(tmp)
    # Only the test runs the check, so it sees its first decision.
    DeployWorld.configure(world, "blue", every: 600_000)
    test = self()
    start_supervised!(Deploy.Supervisor.child_spec(work: [], stop: &send(test, {:stopped, &1})))
    DeployWorld.eventually(fn -> DeployWorld.lock_status() == :holding end, "Blue holds no lock")

    green = DeployWorld.commit(world, "green.txt")
    _running = DeployWorld.commit(world, "running.txt", "pending")
    {:ok, %{world: world, green: green}}
  end

  defwhen ~r/^Conductor looks for a new version of itself\z/, _, _context do
    {:ok, %{decision: Check.check()}}
  end

  defthen ~r/^it deploys the newest master commit whose CI passed\z/, _, %{
    world: world,
    green: green,
    decision: decision
  } do
    # The first check of the Poller may start the Deploy before the check of the test.
    assert decision in [{:deploy, green}, :skip]

    DeployWorld.eventually(
      fn -> DeployWorld.lock_line(world) == "green #{green}" end,
      "Green holds no lock at the green commit"
    )

    :ok
  end

  # A reversible Card of `repo` with @text, which the Owner moved into Build, and whose open pull request at @head has
  # green CI and a passed code review.
  defp green_card(repo) do
    card = Twin.add_card(repo)
    Twin.ci_on_master(repo)
    Twin.write_card(card, @text)
    Twin.move(card, "Build")
    Twin.open_pull_request(card, @head, ["lib/report.ex", "guides/report.md"])
    Twin.ci(card, "success")

    :ok =
      Gitea.add_comment(
        card,
        MarkerSignature.sign(card, Comment.text(@passed_review, @head, "v1:inputs"))
      )

    card
  end

  # The reason of each run of `command` in the action log of `card`.
  defp reasons(card, command) do
    {:ok, actions} = StateKeeper.actions_of(card)
    for %{command: ^command, reason: reason} <- actions, do: reason
  end

  defp forget(repo), do: StateKeeper.update(%MasterCI{repo: repo, master_commits: []})
end
