defmodule Conductor.Features.Conductor425Test do
  # dendral/conductor#425: a milestone of the GitHost whose description holds a `gherkin` block is an Epic, and each
  # Card in that milestone is a Card of the Epic (guides/architecture/card-lifecycle.md, "Epic done"). The steps drive
  # the real Gitea Adapter through the Gitea twin (test/support/adapters/git_host/gitea/twin.ex): each commit of a pull
  # request holds its own files, and the GitHost Sensor reads the Epic test from the commit. Each Scenario runs in a
  # repo of its own, since the StateKeeper is one process for all tests: the twin numbers its milestones and Cards, so
  # "milestone 7" and "conductor#417" name the twin's own milestone and Card.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config, and the StateKeeper is a
  # named process.
  use Cabbage.Feature, async: false, file: "conductor-425.feature"

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.FakeAISession
  alias Conductor.FakeReviewer
  alias Conductor.Inputs.Sensors
  alias Conductor.StateKeeperReads
  alias Conductor.Test.CardText

  @feature """
  Feature: Pages count days in the Owner's time zone
    As the Owner
    So that a day on a page is my day
    I want each page to count days in my time zone

    Scenario: An evening is still today
      Given the Owner's zone is America/New_York and the time is 2026-12-10 00:25 UTC
      When the Owner opens the Progress page
      Then the row of today counts the evening
  """

  # The Feature with no Scenario "An evening is still today": the Epic test of a Card that has not caught up.
  @other """
  Feature: Pages count days in the Owner's time zone
    As the Owner
    So that a day on a page is my day
    I want each page to count days in my time zone

    Scenario: A morning is today
      Given the time is 2026-12-10 14:00 UTC
      When the Owner opens the Progress page
      Then the row of today counts the morning
  """

  @epic_title "Owner-zone dates"

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    start_supervised!(FakeAISession)
    start_supervised!(FakeReviewer)
    repo = "conductor-#{System.unique_integer([:positive])}"
    background(repo)
    {:ok, %{repo: repo, epic_title: @epic_title}}
  end

  # Background. Cabbage 0.4 reads a Background but runs none of its steps, so the setup runs them:
  #   Given the milestone 7 "Owner-zone dates" of the repo conductor
  #   And its description holds a gherkin block with the Scenario "An evening is still today"
  defp background(repo) do
    Twin.add_milestone(repo, @epic_title)

    Twin.describe_milestone(
      repo,
      @epic_title,
      "Pages count days.\n\n```gherkin\n" <> @feature <> "```\n"
    )
  end

  # Scenario: A Card of the milestone is a Card of the Epic

  defgiven ~r/^the Card conductor#417 is in the milestone 7 and its text has no Epic line\z/,
           _,
           %{repo: repo, epic_title: title} do
    card = new_card(repo, title)
    refute elem(Gitea.card(card), 1).body =~ "Epic:"
    {:ok, %{card: card}}
  end

  defgiven ~r/^the Epic test of conductor#417's newest commit does not hold "An evening is still today"\z/,
           _,
           %{repo: repo, card: card, epic_title: title} do
    epic = epic(repo, title)
    Twin.open_pull_request(card, "c0ffee1", ["lib/report.ex"])

    Twin.commit_tree(repo, "c0ffee1", %{
      feature_path(epic) => @other,
      runner_path(epic) => runner()
    })

    Twin.ci(card, "success")
    :ok
  end

  defwhen ~r/^the GitHost Sensor reads (?<name>conductor#\d+)\z/, _, %{card: card} do
    ticks(card, 2)
    :ok
  end

  defthen ~r/^the Check EpicTestMatchesFeature gives Fail for conductor#417\z/, _, %{card: card} do
    assert Twin.statuses(card)["conductor/EpicTestMatchesFeature"] == "failure"
    assert StateKeeperReads.stage(card) == :build
  end

  # Scenario: The merge that makes the Epic test pass closes the milestone

  defgiven ~r/^the Epic test on the merged commit of conductor#417 holds the Feature and carries no gap tag\z/,
           _,
           %{repo: repo, epic_title: title} do
    card = new_card(repo, title)
    epic = epic(repo, title)
    # Irreversible, so the Owner's merge is the merge: Conductor does not merge it first.
    Twin.label(card, "change/irreversible")
    Twin.open_pull_request(card, "c0ffee1", ["lib/report.ex", runner_path(epic)])

    Twin.commit_tree(repo, "c0ffee1", %{
      feature_path(epic) => @feature,
      runner_path(epic) => runner()
    })

    Twin.ci(card, "success")
    ticks(card, 2)
    assert Twin.statuses(card)["conductor/EpicTestMatchesFeature"] == "success"
    {:ok, %{card: card}}
  end

  defwhen ~r/^conductor#417 steps into Done\z/, _, %{card: card} do
    Twin.owner_merges(card)
    ticks(card, 3)
    assert StateKeeperReads.stage(card) == :done
    :ok
  end

  defthen ~r/^CloseEpic writes one comment on conductor#417 that names the commit\z/,
          _,
          %{card: card} do
    assert [comment] = closing_comments(card)
    assert comment =~ "c0ffee1"

    # More walks of the Card in Done write no second comment.
    ticks(card, 2)
    assert [_one] = closing_comments(card)
  end

  # The comments on the Card that close its Epic: Conductor writes others on the Card too, such as its code review.
  defp closing_comments(card), do: Enum.filter(Twin.comments(card), &(&1 =~ "<!-- epic-closed "))

  defthen ~r/^CloseEpic closes the milestone 7\z/, _, %{repo: repo, epic_title: title} do
    assert Twin.milestone_state(repo, title) == "closed"
  end

  # Scenario: A plain milestone is no Epic

  defgiven ~r/^the milestone 1 "(?<title>[^"]+)" has no gherkin block in its description\z/,
           %{title: title},
           %{repo: repo} do
    Twin.add_milestone(repo, title)
    Twin.describe_milestone(repo, title, "The Cards of the Known breaks list.")
    {:ok, %{plain_title: title}}
  end

  defgiven ~r/^the Card conductor#500 is in the milestone 1\z/,
           _,
           %{repo: repo, plain_title: title} do
    card = new_card(repo, title)
    Twin.open_pull_request(card, "c0ffee1", ["lib/report.ex"])
    Twin.ci(card, "success")
    {:ok, %{card: card}}
  end

  defthen ~r/^the Check EpicTestMatchesFeature gives Pass for conductor#500\z/, _, %{card: card} do
    assert Twin.statuses(card)["conductor/EpicTestMatchesFeature"] == "success"
    refute Map.has_key?(StateKeeperReads.facts(card), :epic)
  end

  # A reversible Card in the milestone `title` of `repo`, whose text passes SpecValid and names no Epic, moved into
  # Build by the Owner.
  defp new_card(repo, title) do
    card = Twin.add_card(repo)
    Twin.write_card(card, CardText.valid())
    Twin.put_milestone(card, title)
    Twin.move(card, "Build")
    tick(card)
    card
  end

  # The Epic of the milestone `title` of `repo`, as Conductor names it: `<repo>#m<id>`.
  defp epic(repo, title), do: repo <> "#m" <> Integer.to_string(Twin.milestone_id(repo, title))

  defp feature_path(epic),
    do: "test/features/epic-" <> String.replace(epic, "#", "-") <> ".feature"

  defp runner_path(epic),
    do: "test/features/epic_" <> String.replace(epic, ~r/[#-]/, "_") <> "_test.exs"

  # The runner of the Epic test, with no :gap tag.
  defp runner,
    do: "defmodule EpicTest do\n  use Cabbage.Feature, file: \"epic.feature\"\nend\n"

  defp ticks(card, n), do: for(_n <- 1..n, do: tick(card))

  # One tick of the Poller for one Card: each Sensor reads it, and ObanUniqueJob runs each Command picked.
  defp tick(card) do
    :ok = BoardActions.read_column(card)
    :ok = Sensors.GitHost.read(card)
    Oban.drain_queue(queue: :default)
  end
end
