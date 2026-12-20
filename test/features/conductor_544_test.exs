defmodule Conductor.Features.Conductor544Test do
  # dendral/conductor#544: Conductor reads the failed commits of a Card's pull request from the commit statuses on
  # Gitea, so a restart keeps the count, and the Fresh Start comes at the second failed commit. The steps drive the
  # real Gitea Adapter through the Gitea twin (test/support/adapters/git_host/gitea/twin.ex), and the real GitHost
  # Sensor and StateKeeper. An empty start deletes the saved copy of the Card and restarts the StateKeeper, as a start
  # after card conductor#545 does.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config, and the StateKeeper is a
  # named process.
  use Cabbage.Feature, async: false, file: "conductor-544.feature"

  import Conductor.MergeBudgetSteps, only: [restart: 0]

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.Core.Facts
  alias Conductor.FakeAISession
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.Sensors
  alias Conductor.Runtime.Storage.CardState
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.StateKeeperReads
  alias Conductor.Test.CardText

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    start_supervised!(FakeAISession)
    :ok
  end

  # Scenario: A restart keeps two failed commits

  defgiven ~r/^a Card in Build whose pull request has two commits with failed CI\z/, _, _ do
    card = card_in_build()
    red_commit(card, "c0ffee1")
    red_commit(card, "c0ffee2")
    {:ok, %{card: card}}
  end

  defwhen ~r/^Conductor starts empty and reads the pull request\z/, _, %{card: card} do
    empty_start(card)
    ticks(card, 3)
    :ok
  end

  defthen ~r/^the Card's failed commits are both commits, oldest first, and the CommandPicker picks the Fresh Start once\z/,
          _,
          %{card: card} do
    assert failed_commits(card) == ["c0ffee1", "c0ffee2"]
    assert FakeAISession.fresh_starts() == [card]
    :ok
  end

  # Scenario: A commit failed while Conductor was down

  defgiven ~r/^a Card in Build whose first commit failed CI while Conductor ran, and whose second commit failed while it was down\z/,
           _,
           _ do
    card = card_in_build()
    red_commit(card, "c0ffee1")
    ticks(card, 1)
    assert failed_commits(card) == ["c0ffee1"]

    # Conductor is down: it reads neither the push nor the red CI of the second commit.
    red_commit(card, "c0ffee2")
    empty_start(card)
    {:ok, %{card: card}}
  end

  defwhen ~r/^Conductor reads the pull request\z/, _, %{card: card} do
    ticks(card, 1)
    :ok
  end

  defthen ~r/^the Card's failed commits are both commits\z/, _, %{card: card} do
    assert failed_commits(card) == ["c0ffee1", "c0ffee2"]
    :ok
  end

  # Scenario: A green commit adds nothing

  defgiven ~r/^a Card whose pull request has one commit with failed CI and one with green CI\z/,
           _,
           _ do
    card = card_in_build()
    red_commit(card, "c0ffee1")
    ticks(card, 1)
    Twin.push(card, "c0ffee2", "")
    Twin.ci(card, "success")
    {:ok, %{card: card}}
  end

  defthen ~r/^the Card's failed commits are the first commit only\z/, _, %{card: card} do
    assert failed_commits(card) == ["c0ffee1"]

    # A red third commit: Gitea gives the first and the third, and the green commit stays out.
    red_commit(card, "c0ffee3")
    ticks(card, 1)
    assert failed_commits(card) == ["c0ffee1", "c0ffee3"]
    :ok
  end

  # Beyond the scenarios: the Success Criteria of conductor#544.

  # Code/technical: the same pull request gives the same failed commits on a warm start and on an empty start.
  test "a warm start and an empty start read the same failed commits of the same pull request" do
    card = card_in_build()
    red_commit(card, "c0ffee1")
    red_commit(card, "c0ffee2")

    restart()
    ticks(card, 1)
    warm = failed_commits(card)

    empty_start(card)
    ticks(card, 1)

    assert warm == ["c0ffee1", "c0ffee2"]
    assert failed_commits(card) == warm
  end

  # User-facing: a Deploy while a Card has two failed commits, then the Engineer pushes a third red commit. The Engineer
  # gets a Fresh Start for it, and no prompt of a red CI. The Deploy starts Conductor with no saved copy, as after card
  # conductor#545.
  test "after a Deploy, a third red commit gives a Fresh Start and no prompt of a red CI" do
    card = card_in_build()
    red_commit(card, "c0ffee1")
    ticks(card, 1)
    red_commit(card, "c0ffee2")
    ticks(card, 1)
    assert FakeAISession.fresh_starts() == [card]

    empty_start(card)
    ticks(card, 1)
    HookPass.send(card, "Stop", DateTime.utc_now(), %{})

    red_commit(card, "c0ffee3")
    ticks(card, 2)

    assert FakeAISession.fresh_starts() == [card, card]
    assert FakeAISession.prompts() == [{card, "c0ffee1"}]
  end

  # A Card in Build whose Engineer runs and waits between turns, so a Fresh Start types at once (conductor#274).
  defp card_in_build do
    card = Twin.add_card()
    Twin.write_card(card, CardText.valid())
    Twin.move(card, "Build")
    ticks(card, 1)
    HookPass.send(card, "Stop", DateTime.utc_now(), %{})
    card
  end

  # The Engineer pushes `head`, the first push opens the pull request, and CI fails on it.
  defp red_commit(card, head) do
    if Twin.pull_request(card),
      do: Twin.push(card, head, ""),
      else: Twin.open_pull_request(card, head, ["lib/report.ex"])

    Twin.ci(card, "failure")
  end

  # Conductor starts with no saved copy of the Card, as after card conductor#545.
  defp empty_start(card) do
    if saved = Repo.get(CardState, card), do: Repo.delete!(saved)
    restart()
  end

  defp failed_commits(card), do: Facts.failed_commits(StateKeeperReads.facts(card))

  defp ticks(card, n), do: for(_n <- 1..n, do: tick(card))

  # One tick of the Poller for one Card: each Sensor reads it, and ObanUniqueJob runs each Command picked.
  defp tick(card) do
    :ok = BoardActions.read_column(card)
    :ok = Sensors.GitHost.read(card)
    Oban.drain_queue(queue: :default)
  end
end
