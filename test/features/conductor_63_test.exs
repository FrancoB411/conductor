defmodule Conductor.Features.Conductor63Test do
  # dendral/conductor#63: the real Gitea Adapter drives a Card through the Gitea twin (test/support/adapters/git_host/gitea/twin.ex), a
  # stateful copy of the Gitea routes that Bandit serves on a local port for the whole suite.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the walking skeleton names the Gitea module as the GitHost Adapter in the app's config, and the
  # StateKeeper is a named process. The other scenarios need no change of config; scenario 4 runs two tests at once.
  use Cabbage.Feature, async: false, file: "conductor-63.feature"

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.Adapters.GitHost.Gitea.Twin.Contract
  alias Conductor.BoardActions
  alias Conductor.Inputs.Sensors
  alias Conductor.StateKeeperReads

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    :ok
  end

  # Scenario: The twin keeps state between calls

  defgiven ~r/^a Gitea twin seeded with one Card in Draft\z/, _, _ do
    card = Twin.add_card()
    assert Gitea.column(card) == {:ok, "Draft"}
    {:ok, %{card: card}}
  end

  defwhen ~r/^the Gitea Adapter adds a label to the Card and then reads the Card\z/, _, %{
    card: card
  } do
    assert Gitea.add_label(card, "Building") == :ok
    {:ok, %{read: Gitea.column(card)}}
  end

  # The Gitea Adapter has no call that reads a label (ADR 0016: no lib/ function for a test), so the test reads the
  # label from the twin, after the Adapter's own read of the Card.
  defthen ~r/^the Gitea Adapter reads the new label\z/, _, %{card: card, read: read} do
    assert read == {:ok, "Draft"}
    assert Twin.labels(card) == ["Building"]
  end

  # Scenario: A Card walks from Draft to Done with no real Gitea

  defgiven ~r/^a Gitea twin seeded with one Card and its pull request\z/, _, _ do
    # The StateKeeper keeps the Cards of every test by name, so the walking skeleton names a repository of its own.
    card = Twin.add_card("skeleton-#{System.unique_integer([:positive])}")
    {:ok, %{card: card}}
  end

  defwhen ~r/^the walking-skeleton scenario runs with the real Gitea Adapter\z/, _, %{card: card} do
    with_gitea_adapter(fn ->
      start_supervised!(Conductor.FakeEngineer)

      # The Owner drags the Card into Build; Conductor starts its Engineer and adds the Building label.
      Twin.move(card, "Build")
      tick(card)
      assert StateKeeperReads.stage(card) == :build

      # The Engineer opens the pull request, and CI passes on it.
      Twin.open_pull_request(card, "c0ffee1")
      Twin.ci(card, "success")

      # Conductor moves the Card into Review, merges the green pull request, and moves the Card into Done.
      tick(card)
      tick(card)
      tick(card)
    end)

    :ok
  end

  defthen ~r/^the twin holds the Card in Done and its pull request merged\z/, _, %{card: card} do
    assert StateKeeperReads.stage(card) == :done
    assert Twin.column(card) == "Done"
    assert Twin.labels(card) == ["Building"]
    assert %{state: "closed", merged: true} = Twin.pull_request(card)
  end

  # Scenario: The twin answers the same as the real Gitea

  defgiven ~r/^each recorded real Gitea answer in test\/cassettes\z/, _, _ do
    answers = Contract.recorded()
    assert answers != []
    {:ok, %{answers: answers}}
  end

  defwhen ~r/^the Gitea Adapter sends the same request to a seeded twin\z/, _, %{answers: answers} do
    {:ok, %{pairs: Enum.map(answers, &{&1, Contract.ask_twin(&1)})}}
  end

  defthen ~r/^the twin's answer has the same fields the Gitea Adapter reads\z/, _, %{pairs: pairs} do
    assert Enum.flat_map(pairs, fn {recorded, twin} -> Contract.differences(recorded, twin) end) ==
             []
  end

  # Scenario: Two tests do not share a twin

  defgiven ~r/^two scenario tests that run at the same time\z/, _, _ do
    {:ok, %{tests: [{0, "Build"}, {1, "Review"}]}}
  end

  # Each test runs in its own process and makes its own test org, as two async tests do.
  defwhen ~r/^each changes its own Card\z/, _, %{tests: tests} do
    seen =
      tests
      |> Task.async_stream(&change_own_card/1, timeout: :infinity)
      |> Enum.map(fn {:ok, seen} -> seen end)

    {:ok, %{seen: seen}}
  end

  defthen ~r/^neither test sees the other test's change\z/, _, %{seen: [first, second]} do
    # Both Cards are conductor#1, each on the Board of its own test org, so a mix-up of the two would show here.
    assert first == %{
             column: {:ok, "Build"},
             head: "head-0",
             build: {:ok, ["conductor#1"]},
             review: {:ok, []}
           }

    assert second == %{
             column: {:ok, "Review"},
             head: "head-1",
             build: {:ok, []},
             review: {:ok, ["conductor#1"]}
           }
  end

  # One test: it makes its test org and its Card, moves the Card into its own column and opens its own pull request,
  # then reads its Card, its pull request and the two columns of its Board.
  defp change_own_card({index, column}) do
    Twin.new_org()
    card = Twin.add_card()
    :ok = Gitea.move(card, column)
    Twin.open_pull_request(card, "head-#{index}")
    {:ok, pull} = Gitea.pull_request(card)

    %{
      column: Gitea.column(card),
      head: pull.head,
      build: Gitea.cards_in("Build"),
      review: Gitea.cards_in("Review")
    }
  end

  # One tick of the Poller for one Card: each Sensor reads it, and ObanUniqueJob runs each Command picked.
  defp tick(card) do
    :ok = BoardActions.read_column(card)
    :ok = Sensors.GitHost.read(card)
    Oban.drain_queue(queue: :default)
  end

  # The walking skeleton turns the merge on (as conductor_15_test.exs), and names the Gitea module as the GitHost
  # Adapter, so every process reaches the twin through the real Gitea module. It puts the config back after.
  defp with_gitea_adapter(fun) do
    host = Application.fetch_env!(:conductor, :git_host)
    Application.put_env(:conductor, :git_host, Gitea)
    Application.put_env(:conductor, :auto_merge, true)

    try do
      fun.()
    after
      Application.put_env(:conductor, :git_host, host)
      Application.put_env(:conductor, :auto_merge, false)
    end
  end
end
