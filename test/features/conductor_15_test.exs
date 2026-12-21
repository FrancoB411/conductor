defmodule Conductor.Features.Conductor15Test do
  # dendral/conductor#15: a Card moves from Draft to Done through every part of the Conductor loop.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper and the test GitHost are named processes, and ObanUniqueJob writes to the shared sandbox.
  use Cabbage.Feature, async: false, file: "conductor-15.feature"

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Authorizer
  alias Conductor.BoardActions
  alias Conductor.Inputs.Sensors
  alias Conductor.Runtime.EventBus
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Scope
  alias Conductor.StateKeeperReads

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    start_supervised!(Fake)

    # A Card in Build with no pull request starts its Engineer (conductor#20), on the test Engineer.
    start_supervised!(Conductor.FakeAISession)

    # Each scenario has its own Card, because the StateKeeper keeps the Cards of the earlier scenarios.
    card = "conductor##{System.unique_integer([:positive])}"
    Fake.add_card(card)
    {:ok, %{card: card}}
  end

  # Scenario: The Owner moves the Card into Build

  defgiven ~r/^a Card in Draft on the test GitHost\z/, _, %{card: card} do
    read(card)
    assert StateKeeperReads.stage(card) == :draft
    :ok
  end

  defwhen ~r/^the Owner moves the Card into the Build column\z/, _, %{card: card} do
    Fake.move(card, "Build")
    read(card)
    :ok
  end

  defthen ~r/^Conductor shows the Card in Build\z/, _, %{card: card} do
    assert StateKeeperReads.stage(card) == :build
  end

  # Scenario: The Engineer opens a pull request

  defgiven ~r/^a Card in Build\z/, _, %{card: card} do
    in_build(card)
    :ok
  end

  defwhen ~r/^the Engineer opens a pull request for the Card\z/, _, %{card: card} do
    # A Card goes to Review only when CI passed on its pull request (conductor#20).
    Fake.open_pull_request(card, "c0ffee1")
    Fake.ci_passed(card)
    read(card)

    # The code review runs in Build right after the first green CI, and the next read finds its Pass (conductor#630).
    review(card)
    :ok
  end

  defthen ~r/^Conductor shows the Card in Review\z/, _, %{card: card} do
    assert StateKeeperReads.stage(card) == :review
  end

  # Scenario: Conductor merges a green pull request

  defgiven ~r/^a Card in Review\z/, _, %{card: card} do
    in_review(card)
    :ok
  end

  defwhen ~r/^CI passes on its pull request\z/, _, %{card: card} do
    Fake.ci_passed(card)
    read(card)
    # The code review of the green commit runs, and the next read finds its Pass (conductor#165).
    review(card)
    run_commands()
    read(card)
    :ok
  end

  defthen ~r/^Conductor merges the pull request, and Conductor shows the Card in Done\z/, _, %{
    card: card
  } do
    assert Fake.merges(card) == 1
    assert StateKeeperReads.stage(card) == :done
  end

  # Scenario: Conductor merges once

  defgiven ~r/^a Card in Review whose CI passed\z/, _, %{card: card} do
    StateKeeperReads.subscribe_to_events()
    in_review(card)
    assert_receive {:event, %{card: ^card, fix: :merge_pull_request} = event}
    {:ok, %{event: event}}
  end

  defwhen ~r/^the StateKeeper publishes the same Event two times\z/, _, %{event: event} do
    EventBus.publish(event)
    EventBus.publish(event)
    run_commands()
    :ok
  end

  defthen ~r/^Conductor merges the pull request one time\z/, _, %{card: card} do
    assert Fake.merges(card) == 1
  end

  # Scenario: Only Conductor and the Owner merge

  defgiven ~r/^the merge action of the policy\z/, _, _ do
    {:ok, %{action: :merge_pull_request}}
  end

  defwhen ~r/^the system Scope, the Owner's Scope and an Engineer's Scope ask the Authorizer\z/,
          _,
          %{action: action} do
    scopes = [
      Scope.system(),
      %Scope{account: "dendral-owner", role: :owner},
      %Scope{account: "engineer-1", role: :engineer}
    ]

    {:ok, %{answers: Enum.map(scopes, &Authorizer.authorize(&1, action))}}
  end

  defthen ~r/^the Authorizer allows the system Scope and the Owner, and refuses the Engineer\z/,
          _,
          %{answers: answers} do
    assert answers == [:ok, :ok, {:error, :unauthorized}]
  end

  # The test asks each Sensor to read one time; a loop that reads at an interval comes with the Timers cards.
  defp read(card) do
    :ok = BoardActions.read_column(card)
    :ok = Sensors.GitHost.read(card)
  end

  defp in_build(card) do
    Fake.move(card, "Build")
    read(card)
    assert StateKeeperReads.stage(card) == :build
  end

  defp in_review(card) do
    in_build(card)
    Fake.open_pull_request(card, "c0ffee1")
    Fake.ci_passed(card)
    read(card)
    # The code review passes in Build before the move to Review (conductor#630).
    review(card)
    assert StateKeeperReads.stage(card) == :review
  end

  # The code review that the walk picked runs, and the GitHost Sensor reads its Pass (conductor#165): the test
  # Reviewer passes every pull request.
  defp review(card) do
    run_commands()
    read(card)
  end

  # ObanUniqueJob runs each Command it holds (Oban runs no queue in the tests: config/test.exs).
  defp run_commands, do: Oban.drain_queue(queue: :default)
end
