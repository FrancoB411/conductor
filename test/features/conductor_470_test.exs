defmodule Conductor.Features.Conductor470Test do
  # dendral/conductor#470: a Check that waits on outside work, such as CIEnded while CI runs or waits in the queue,
  # gives Wait, and Conductor posts it as `pending`, never as `failure`. The scenarios drive the real Gitea Adapter
  # through the Gitea twin (test/support/adapters/git_host/gitea/twin.ex), as test/features/conductor_54_test.exs does.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config, and the StateKeeper is a
  # named process.
  use Cabbage.Feature, async: false, file: "conductor-470.feature"

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.Core.Lifecycle.Checks.CIEnded
  alias Conductor.Inputs.Sensors
  alias Conductor.StateKeeperReads

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    start_supervised!(Conductor.FakeAISession)
    :ok
  end

  # Scenario: CI waits in the queue

  defgiven ~r/^a pull request whose CI runs are queued\z/, _, _ do
    {:ok, %{card: card_with_ci("pending")}}
  end

  defwhen ~r/^Conductor posts its Checks on the head commit\z/, _, %{card: card} do
    tick(card)
  end

  defthen ~r/^conductor\/CIEnded is pending on that commit\z/, _, %{card: card} do
    assert %{result: :wait} = StateKeeperReads.results(card)[CIEnded]
    assert Twin.statuses(card)["conductor/CIEnded"] == "pending"
    assert Twin.descriptions(card)["conductor/CIEnded"] == "waits"
    refute "failure" in Map.values(Twin.statuses(card))
  end

  # Scenario: CI ends

  defgiven ~r/^CI ended green or red on the head commit\z/, _, _ do
    {:ok, %{cards: [card_with_ci("success"), card_with_ci("failure")]}}
  end

  defwhen ~r/^Conductor posts its Checks\z/, _, %{cards: cards} do
    Enum.each(cards, &tick/1)
  end

  defthen ~r/^conductor\/CIEnded is success\z/, _, %{cards: cards} do
    for card <- cards do
      assert Twin.statuses(card)["conductor/CIEnded"] == "success", card
    end
  end

  # Scenario: Conductor's own statuses never make CI red

  defgiven ~r/^a commit whose only red status is a conductor\/ status\z/, _, _ do
    card = card_with_ci("pending")
    org = Application.fetch_env!(:conductor, Gitea)[:org]
    [repo, _number] = String.split(card, "#")

    # A red conductor/ status, also one that links to a Gitea Actions job: Gitea's combined state is `failure` now.
    Twin.post_status(
      card,
      "conductor/CIEnded",
      "failure",
      "/#{org}/#{repo}/actions/runs/2/jobs/3"
    )

    {:ok, %{card: card}}
  end

  defwhen ~r/^Conductor reads the CI state of the commit\z/, _, %{card: card} do
    {:ok, %{read: Gitea.pull_request(card)}}
  end

  defthen ~r/^the CI state comes from the CI jobs only\z/, _, %{read: read} do
    assert {:ok, %{ci: "pending"}} = read
  end

  # A Card of its own repository in Build, with an open pull request whose one CI job has the state `ci`. The
  # StateKeeper keeps the Cards of every test by name.
  defp card_with_ci(ci) do
    card = Twin.add_card("waits-#{System.unique_integer([:positive])}")
    Twin.move(card, "Build")
    tick(card)
    Twin.open_pull_request(card, "c0ffee1", ["lib/conductor.ex"])
    Twin.ci(card, ci)
    card
  end

  # One tick of the Poller for one Card: each Sensor reads it, and ObanUniqueJob runs each Command picked.
  defp tick(card) do
    :ok = BoardActions.read_column(card)
    :ok = Sensors.GitHost.read(card)
    Oban.drain_queue(queue: :default)
    :ok
  end
end
