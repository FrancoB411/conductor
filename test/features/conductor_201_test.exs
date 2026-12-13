defmodule Conductor.Features.Conductor201Test do
  # dendral/conductor#201: the Owner states a goal as an Epic Feature, and Conductor closes the Epic when the Epic test
  # of its Scenarios passes (guides/architecture/card-lifecycle.md, "Epic done"). Since conductor#425 the Epic is a
  # milestone whose description holds the Feature, and its Cards are the Cards of the milestone. The steps drive the
  # real Gitea Adapter through the Gitea twin (test/support/adapters/git_host/gitea/twin.ex): each commit of a pull request holds
  # its own files, and the GitHost Sensor reads the Epic test from the commit.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config, and the StateKeeper is a
  # named process.
  use Cabbage.Feature, async: false, file: "conductor-201.feature"

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.FakeAISession
  alias Conductor.FakeReviewer
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.Sensors
  alias Conductor.StateKeeperReads
  alias Conductor.Test.CardText

  @two_scenarios """
  Feature: The report lists the Cards
    As the Owner
    So that I see each Card
    I want a report

    Scenario: The report lists a Card
      Given a Card
      When the report runs
      Then it lists the Card

    Scenario: The report lists its tests
      Given a Card with tests
      When the report runs
      Then it lists the tests
  """

  # The Feature as the first Card of the Epic wrote it, before the Owner added the second Scenario.
  @one_scenario """
  Feature: The report lists the Cards
    As the Owner
    So that I see each Card
    I want a report

    Scenario: The report lists a Card
      Given a Card
      When the report runs
      Then it lists the Card
  """

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    start_supervised!(FakeAISession)
    start_supervised!(FakeReviewer)
    :ok
  end

  # Scenario: The last Card of an Epic merges

  defgiven ~r/^an Epic whose Epic test fails only on one Scenario\z/, _, _ do
    {epic, repo} = new_epic(@two_scenarios)
    # On master the second Scenario carries the :gap tag: it does not pass yet.
    Twin.commit_file(repo, feature_path(epic), @two_scenarios)
    Twin.commit_file(repo, runner_path(epic), runner(gap: true))
    {:ok, %{epic: epic, repo: repo}}
  end

  defgiven ~r/^a Card of the Epic that makes that Scenario pass\z/, _, %{epic: epic, repo: repo} do
    card = new_card(repo, epic)
    # Irreversible, so the Owner's merge is the merge: Conductor does not merge it first.
    Twin.label(card, "change/irreversible")
    Twin.open_pull_request(card, "c0ffee1", ["lib/report.ex", runner_path(epic)])

    Twin.commit_tree(repo, "c0ffee1", %{
      feature_path(epic) => @two_scenarios,
      runner_path(epic) => runner(gap: false)
    })

    Twin.ci(card, "success")
    ticks(card, 2)
    assert Twin.statuses(card)["conductor/EpicTestMatchesFeature"] == "success"
    {:ok, %{card: card}}
  end

  defwhen ~r/^the Card merges\z/, _, %{card: card} do
    Twin.owner_merges(card)
    ticks(card, 3)
    :ok
  end

  defthen ~r/^Conductor closes the Epic with one comment that names the merge\z/,
          _,
          %{card: card, epic: epic} do
    assert StateKeeperReads.stage(card) == :done
    assert milestone_state(epic) == "closed"
    assert [comment] = closing_comments(card)
    assert comment =~ "c0ffee1"

    # A Card of the Epic whose Epic test still carries a :gap tag closes no Epic.
    {gap_epic, repo} = new_epic(@two_scenarios)
    gap_card = new_card(repo, gap_epic)
    Twin.label(gap_card, "change/irreversible")
    Twin.open_pull_request(gap_card, "c0ffee2", ["lib/report.ex"])

    Twin.commit_tree(repo, "c0ffee2", %{
      feature_path(gap_epic) => @two_scenarios,
      runner_path(gap_epic) => runner(gap: true)
    })

    Twin.ci(gap_card, "success")
    tick(gap_card)
    Twin.owner_merges(gap_card)
    ticks(gap_card, 2)
    assert StateKeeperReads.stage(gap_card) == :done
    assert milestone_state(gap_epic) == "open"
    assert closing_comments(gap_card) == []
  end

  # Scenario: A Card with a stale Epic test waits in Build

  defgiven ~r/^an Epic whose Feature changed after its Epic test was written\z/, _, _ do
    {epic, repo} = new_epic(@two_scenarios)
    {:ok, %{epic: epic, repo: repo}}
  end

  defwhen ~r/^a Card of the Epic reaches BuildToReview\z/, _, %{epic: epic, repo: repo} do
    card = new_card(repo, epic)
    # The Engineer ended its turn: a notice reaches it only between its turns (conductor#57).
    HookPass.send(card, "Stop", DateTime.utc_now(), %{})
    Twin.open_pull_request(card, "c0ffee1", ["lib/report.ex"])

    Twin.commit_tree(repo, "c0ffee1", %{
      feature_path(epic) => @one_scenario,
      runner_path(epic) => runner(gap: false)
    })

    Twin.ci(card, "success")
    ticks(card, 3)
    {:ok, %{card: card, repo: repo}}
  end

  defthen ~r/^EpicTestMatchesFeature gives Fail, and the Engineer updates the Epic test\z/,
          _,
          %{card: card, epic: epic, repo: repo} do
    assert Twin.statuses(card)["conductor/EpicTestMatchesFeature"] == "failure"
    assert StateKeeperReads.stage(card) == :build
    assert [{^card, notice}] = FakeAISession.notices()
    assert notice =~ feature_path(epic)

    # More walks of the same Epic test tell the Engineer nothing again.
    ticks(card, 2)
    assert length(FakeAISession.notices()) == 1

    # The Engineer adds the second Scenario: the Check passes, and the Card goes on.
    Twin.push(card, "c0ffee2", "")

    Twin.commit_tree(repo, "c0ffee2", %{
      feature_path(epic) => @two_scenarios,
      runner_path(epic) => runner(gap: true)
    })

    Twin.ci(card, "success")
    ticks(card, 2)
    assert Twin.statuses(card)["conductor/EpicTestMatchesFeature"] == "success"
  end

  @milestone "The report"

  # An open Epic: the milestone "The report" whose description holds `feature`, in a repo of its own, since the
  # StateKeeper is one process for all tests. It gives the Epic's name, `<repo>#m<id>`, and the repo.
  defp new_epic(feature) do
    repo = "conductor-#{System.unique_integer([:positive])}"
    Twin.describe_milestone(repo, @milestone, "```gherkin\n" <> feature <> "```\n")
    {repo <> "#m" <> Integer.to_string(Twin.milestone_id(repo, @milestone)), repo}
  end

  defp milestone_state(epic) do
    [repo, _id] = String.split(epic, "#", parts: 2)
    Twin.milestone_state(repo, @milestone)
  end

  # The comments on the Card that close its Epic: Conductor writes others on the Card too, such as its code review.
  defp closing_comments(card), do: Enum.filter(Twin.comments(card), &(&1 =~ "<!-- epic-closed "))

  # A reversible Card of the Epic's milestone whose text passes SpecValid, moved into Build by the Owner.
  defp new_card(repo, _epic) do
    card = Twin.add_card(repo)
    Twin.write_card(card, CardText.valid())
    Twin.put_milestone(card, @milestone)
    Twin.move(card, "Build")
    tick(card)
    card
  end

  defp feature_path(epic),
    do: "test/features/epic-" <> String.replace(epic, "#", "-") <> ".feature"

  defp runner_path(epic),
    do: "test/features/epic_" <> String.replace(epic, ~r/[#-]/, "_") <> "_test.exs"

  # The runner of the Epic test, with the second Scenario tagged :gap or not.
  defp runner(gap: gap?) do
    tag = if gap?, do: "  @tag :gap\n", else: ""

    "defmodule EpicTest do\n  use Cabbage.Feature, file: \"epic.feature\"\n" <>
      tag <> "  # the steps of the second Scenario\nend\n"
  end

  defp ticks(card, n), do: for(_n <- 1..n, do: tick(card))

  # One tick of the Poller for one Card: each Sensor reads it, and ObanUniqueJob runs each Command picked.
  defp tick(card) do
    :ok = BoardActions.read_column(card)
    :ok = Sensors.GitHost.read(card)
    Oban.drain_queue(queue: :default)
  end
end
