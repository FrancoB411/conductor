defmodule Conductor.Features.Conductor198Test do
  # dendral/conductor#198: Conductor holds the merge of a Card while a shortcut tag that the Card fixes stays in the
  # code (the NoShortcuts Check). The steps drive the real Gitea Adapter through the Gitea twin
  # (test/support/adapters/git_host/gitea/twin.ex): each commit of the pull request holds its own files, and the
  # FindShortcuts Command reads them from the twin's archive of that commit.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config, and the StateKeeper is a
  # named process.
  use Cabbage.Feature, async: false, file: "conductor-198.feature"

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.FakeAISession
  alias Conductor.FakeReviewer
  alias Conductor.Inputs.Sensors
  alias Conductor.StateKeeperReads
  alias Conductor.Test.CardText

  # A tag in this file would be a tag of this repo, so the texts build "shortcut:" from two parts.
  @mark "short" <> "cut:"

  # The file of the newest commit that holds the tag, and the same file after the Engineer removed it.
  @tagged """
  defmodule Report do
    # #{@mark} [sc-0f9566ea] one line for each Card; the upgrade path is conductor#198
    def lines(card), do: [card]
  end
  """

  @untagged """
  defmodule Report do
    def lines(card), do: [card, "tests"]
  end
  """

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    start_supervised!(FakeAISession)
    start_supervised!(FakeReviewer)
    :ok
  end

  # Scenario: A listed tag stays in the code

  defgiven ~r/^a green Card in Build whose body says "(?<line>[^"]+)"\z/, %{line: line}, _ do
    {card, repo} = new_card(line)
    {:ok, %{card: card, repo: repo}}
  end

  defgiven ~r/^the newest commit still holds that tag\z/, _, %{card: card, repo: repo} do
    Twin.open_pull_request(card, "c0ffee1", ["lib/report.ex"])
    Twin.commit_tree(repo, "c0ffee1", %{"lib/report.ex" => @tagged})
    Twin.ci(card, "success")
    :ok
  end

  defwhen ~r/^the Walk runs BuildToReview\z/, _, %{card: card} do
    ticks(card, 3)
    :ok
  end

  defthen ~r/^NoShortcuts gives Fail, Conductor posts the tag and its file on the Card, and the Card does not merge\z/,
          _,
          %{card: card} do
    assert Twin.statuses(card)["conductor/NoShortcuts"] == "failure"
    assert [found] = searches(card)
    assert found =~ "[sc-0f9566ea]"
    assert found =~ "lib/report.ex:2"

    # NoShortcuts is a Check of BuildToReview since conductor#630, so the tag keeps the Card in Build.
    assert StateKeeperReads.stage(card) == :build
    assert %{merged: false} = Twin.pull_request(card)
    # No code review runs while the tag stays: the walk stops at NoShortcuts first.
    assert FakeReviewer.calls(card) == []

    # More walks of the same commit and the same list search nothing again.
    ticks(card, 2)
    assert length(searches(card)) == 1
  end

  # Scenario: The listed tags are gone

  defgiven ~r/^the same Card after the Engineer removed the tag\z/, _, _ do
    {card, repo} = new_card("Fixes shortcuts: [sc-0f9566ea] (conductor)")
    Twin.open_pull_request(card, "c0ffee1", ["lib/report.ex"])
    Twin.commit_tree(repo, "c0ffee1", %{"lib/report.ex" => @tagged})
    Twin.ci(card, "success")
    ticks(card, 3)
    assert Twin.statuses(card)["conductor/NoShortcuts"] == "failure"

    Twin.push(card, "c0ffee2", "")
    Twin.commit_tree(repo, "c0ffee2", %{"lib/report.ex" => @untagged})
    Twin.ci(card, "success")
    {:ok, %{card: card}}
  end

  defthen ~r/^NoShortcuts gives Pass\z/, _, %{card: card} do
    assert Twin.statuses(card)["conductor/NoShortcuts"] == "success"
    assert [_first, second] = searches(card)
    assert second =~ "commit=c0ffee2"
    assert second =~ "stays= -->"

    # The walk goes on: the code review passes the commit, and Conductor merges the reversible Card.
    assert %{merged: true} = Twin.pull_request(card)
  end

  # A reversible Card whose text passes SpecValid and holds `line`, moved into Build by the Owner, and its repo. Each
  # test makes its Card in a repo of its own, since the StateKeeper is one process for all tests; `line` names that repo
  # for `conductor`.
  defp new_card(line) do
    repo = "conductor-#{System.unique_integer([:positive])}"
    card = Twin.add_card(repo)
    line = String.replace(line, "(conductor)", "(#{repo})")

    Twin.write_card(
      card,
      CardText.valid(put: %{"Now We Can" => "The report lists the tests.\n\n" <> line})
    )

    Twin.move(card, "Build")
    tick(card)
    {card, repo}
  end

  # The search comments on the Card, oldest first.
  defp searches(card), do: Enum.filter(Twin.comments(card), &(&1 =~ "<!-- shortcuts "))

  defp ticks(card, n), do: for(_n <- 1..n, do: tick(card))

  # One tick of the Poller for one Card: each Sensor reads it, and ObanUniqueJob runs each Command picked.
  defp tick(card) do
    :ok = BoardActions.read_column(card)
    :ok = Sensors.GitHost.read(card)
    Oban.drain_queue(queue: :default)
  end
end
