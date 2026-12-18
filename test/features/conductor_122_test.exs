defmodule Conductor.Features.Conductor122Test do
  # dendral/conductor#122: each Transition runs every Check of the tables of card-lifecycle.md, in their order.
  # Scenario 1 drives the real Gitea Adapter through the Gitea twin (test/support/adapters/git_host/gitea/twin.ex): the
  # twin holds the Card's dependency on its blocker, and the column of the blocker. Scenario 2 reads the tables of the
  # guide and compares them with `checks/0` of each Transition.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config, and the StateKeeper, the
  # test Engineer and the test reviewer are named processes.
  use Cabbage.Feature, async: false, file: "conductor-122.feature"

  alias Conductor.Adapters.Activepieces.Flow
  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.Core.Lifecycle.Checks.NoBlockers
  alias Conductor.Core.Lifecycle.Transitions.BuildToReview
  alias Conductor.Core.Lifecycle.Transitions.DraftToBuild
  alias Conductor.Core.Lifecycle.Transitions.ReviewToDone
  alias Conductor.FakeAISession
  alias Conductor.FakeReviewer
  alias Conductor.Inputs.Sensors
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.StateKeeper.Stops
  alias Conductor.Runtime.Storage.Stop
  alias Conductor.StateKeeperReads
  alias Conductor.Test.CardText

  @guide "guides/architecture/card-lifecycle.md"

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

  # Sat 2026-12-05, 1:00 PM EST: the Clock's time of the Poller pass after the move. The twin puts each new Card in
  # Draft on Tue 2026-12-01, so the blocker has waited in Draft for 4 days.
  @now ~U[2026-12-05 18:00:00Z]

  # The time budget of the `blocked` Cause (conductor#122, Open Question 1).
  @budget 1800

  # Each Check of the tables that another Card builds, with that Card's number. The test leaves them out; each of
  # those Cards removes its row when it merges. card 49 built MasterCurrent, card 198 NoShortcuts, card 199 SpecValid
  # and card 201 EpicTestMatchesFeature, so no row is left.
  @built_elsewhere %{}

  # `PullRequestMerged` is "the merge" under the ReviewToDone table, not a row of it, and `Shipped` reads the merge
  # commit after it (conductor#514): both stay last in the code.
  @after_the_table %{ReviewToDone => ["PullRequestMerged", "Shipped"]}

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    start_supervised!(FakeAISession)
    start_supervised!(FakeReviewer)
    :ok
  end

  # Scenario: A Card with an open blocker stays in Draft

  defgiven ~r/^a Card in Draft that names an open blocker\z/, _, _ do
    card = Twin.add_card()
    Twin.write_card(card, @text)
    blocker = Twin.add_card()
    Twin.depend(card, blocker)
    {:ok, %{card: card, blocker: blocker}}
  end

  defwhen ~r/^the Owner moves it into Build\z/, _, %{card: card} do
    Twin.move(card, "Build")
    tick(card)
    :ok
  end

  defthen ~r/^the DraftToBuild Transition fails on NoBlockers\z/,
          _,
          %{card: card, blocker: blocker} do
    assert StateKeeperReads.results(card)[NoBlockers].result == :fail
    assert StateKeeperReads.walk(card).stage == :draft
    assert FakeAISession.starts() == []
    # Conductor moves a Card forward only, from its Stage: the Card stays where the Owner put it.
    assert Twin.column(card) == "Build"

    # Conductor says why: the Card's Stop names the blocker, its column and its days there.
    pass(@now)
    assert [%Stop{cause: "blocked", delayed_at: nil, text: text}] = stops(card)
    assert text =~ blocker
    assert text =~ "in Draft for 4 days"
    assert text =~ "it waits on the Owner"

    # Past its time budget, the Stop is a Delay, and its alert names the blocker (conductor#207; since conductor#182 a
    # Delay writes no comment on the Card).
    Flow.with_flow(fn -> pass(DateTime.add(@now, @budget + 10)) end)
    assert [%Stop{cause: "blocked", delayed_at: %DateTime{}}] = stops(card)
    assert [delay] = Flow.alerts(card)
    assert delay =~ "`blocked`"
    assert delay =~ blocker
    assert delay =~ "in Draft for 4 days"

    # The blocker closes: the next read passes NoBlockers, and the Engineer starts.
    Twin.close(blocker)
    tick(card)
    assert StateKeeperReads.results(card)[NoBlockers].result == :pass
    assert StateKeeperReads.walk(card).stage == :build
    assert [_start] = FakeAISession.starts()
    :ok
  end

  # Scenario: Each Transition lists the Checks of its table

  defgiven ~r/^the tables of card-lifecycle.md\z/, _, _ do
    {:ok, %{guide: File.read!(@guide)}}
  end

  defwhen ~r/^the Engineer reads the Checks of each Transition\z/, _, %{guide: guide} do
    pairs =
      for transition <- [DraftToBuild, BuildToReview, ReviewToDone] do
        designed =
          Enum.reject(table(guide, transition), &Map.has_key?(@built_elsewhere, &1)) ++
            Map.get(@after_the_table, transition, [])

        {transition, designed, Enum.map(transition.checks(), &name/1)}
      end

    {:ok, %{pairs: pairs}}
  end

  defthen ~r/^each Transition lists the Checks of its table, in their order\z/,
          _,
          %{pairs: pairs} do
    for {transition, designed, built} <- pairs do
      assert designed != []

      assert built == designed,
             "#{inspect(transition)} runs #{inspect(built)}; the table of #{@guide} gives #{inspect(designed)}"
    end

    :ok
  end

  # The Check names of the table under the `### <Transition>` heading, in order.
  defp table(guide, transition) do
    heading = name(transition)
    [_, section] = Regex.run(~r/^### #{heading}\n(.*?)(?=^### )/ms, guide)

    ~r/^\| \d+ \| `(\w+)` \|/m
    |> Regex.scan(section, capture: :all_but_first)
    |> List.flatten()
  end

  defp name(module), do: module |> Module.split() |> List.last()

  # One tick of the Poller for one Card: each Sensor reads it, and ObanUniqueJob runs each Command picked.
  # The Git host's Facts first: each scenario's Twin names its Card `conductor#1`, and the StateKeeper keeps the Facts
  # of an earlier scenario's `conductor#1`. A move read before the new blockers would walk on old Facts.
  defp tick(card) do
    :ok = Sensors.GitHost.read(card)
    :ok = BoardActions.read_column(card)
    Oban.drain_queue(queue: :default)
  end

  # The Stop part of one Poller pass at `now`, then each Command it picked, such as the Delay's comment.
  defp pass(now) do
    StopsPass.run(now)
    Oban.drain_queue(queue: :default)
  end

  defp stops(card) do
    {:ok, stops} = Stops.of_card(card)
    stops
  end
end
