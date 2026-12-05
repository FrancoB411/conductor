defmodule Conductor.Features.Conductor193Test do
  # dendral/conductor#193: ReviewToDone lists only the CheckSteps that are new in Review. The Walk stops at the first
  # Fail, so a Card in Review passed every CheckStep of BuildToReview already; a copy of one in ReviewToDone is a
  # second place for one rule. Scenario 1 reads the tables of the guide. Scenario 2 runs the Poller pass on the test
  # GitHost (test/support/adapters/git_host/fake.ex) and the test Engineer (test/support/fake_engineer.ex).
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes.
  use Cabbage.Feature, async: false, file: "conductor-193.feature"

  import Conductor.BoardActions, only: [drag_into_build: 1, reconcile: 0]

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.Core.Lifecycle.Transitions.BuildToReview
  alias Conductor.Inputs.Sensors.Board
  alias Conductor.Inputs.Sensors.Engineers
  alias Conductor.StateKeeperReads

  @guide "guides/architecture/card-lifecycle.md"

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    BoardActions.start_board()
  end

  # Scenario: The ReviewToDone table holds no CheckStep of BuildToReview

  defgiven ~r/^the tables of card-lifecycle.md\z/, _, _context do
    {:ok, %{guide: File.read!(@guide)}}
  end

  defwhen ~r/^an agent compares the ReviewToDone rows with the BuildToReview rows\z/,
          _,
          %{guide: guide} do
    build_to_review = check_steps(guide, "BuildToReview")
    review_to_done = check_steps(guide, "ReviewToDone")
    assert build_to_review != [] and review_to_done != []
    {:ok, %{in_both: Enum.filter(review_to_done, &(&1 in build_to_review))}}
  end

  defthen ~r/^no CheckStep name is in both tables\z/, _, %{in_both: in_both} do
    assert in_both == [], "ReviewToDone repeats #{inspect(in_both)}"
    :ok
  end

  # Scenario: A new commit in Review still shows the Card in Build

  defgiven ~r/^a Card in Review\z/, _, %{card: card} do
    # An Irreversible Card waits on the Owner's merge in Review, so Conductor does not merge it.
    Fake.add_label(card, "Irreversible")
    drag_into_build(card)
    Fake.open_pull_request(card, "c0ffee1")
    Fake.ci_passed(card)
    pass()
    assert StateKeeperReads.stage(card) == :review
    assert Fake.moves(card) == ["Build", "Review"]
    :ok
  end

  defwhen ~r/^the Engineer pushes a new commit and its CI runs\z/, _, %{card: card} do
    # Fake.push leaves the CI of the new commit pending: it runs.
    Fake.push(card, "bad0001")
    pass()
    :ok
  end

  defthen ~r/^the Walk stops at a BuildToReview CheckStep and the Card shows in Build\z/,
          _,
          %{card: card} do
    failed = for {step, %{result: :fail}} <- StateKeeperReads.results(card), do: step
    assert Enum.any?(failed, &(&1 in BuildToReview.check_steps()))

    # Conductor shows a Card by its Stage. It moves a Card on the Board forward only, so the column stays Review.
    assert StateKeeperReads.stage(card) == :build
    :ok
  end

  # The plan of conductor#193 deletes the five rows from the graph too, so the graph and the table name the same steps.
  test "the Mermaid graph of ReviewToDone holds the same CheckSteps as its table" do
    guide = File.read!(@guide)
    [_, graph] = Regex.run(~r/subgraph RTD\[ReviewToDone\](.*?)\n  end/s, guide)

    nodes =
      ~r/^\s+\w+\[(\w+)\]\n/m
      |> Regex.scan(graph <> "\n", capture: :all_but_first)
      |> List.flatten()

    assert nodes == check_steps(guide, "ReviewToDone")
  end

  # The CheckStep names of the table under the `### <transition>` heading, in order.
  defp check_steps(guide, transition) do
    [_, section] = Regex.run(~r/^### #{transition}\n(.*?)(?=^### )/ms, guide)

    ~r/^\| \d+ \| `(\w+)` \|/m
    |> Regex.scan(section, capture: :all_but_first)
    |> List.flatten()
  end

  # One Poller pass: the board reconcile and the Engineers Sensor, then each Command it picked.
  defp pass do
    :ok = Board.read_all()
    :ok = Engineers.read_all()
    reconcile()
  end
end
