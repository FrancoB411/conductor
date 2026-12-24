defmodule Conductor.Features.Conductor747Test do
  # dendral/conductor#747: a `ci-running` Stop belongs to one push. Before it, each turn of the Engineer and each
  # Command of Conductor ended the Stop while CI ran, and a second one started after it: the Performance tray counted
  # one CI round as two, and the time budget of a CI that hangs started again.
  # The steps read the Card through the Gitea twin, as conductor_746_test.exs does, and the tray through the real
  # Measures Sensor and the Progress page, as conductor_671_test.exs does.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the test changes the app's config, and the StateKeeper and the test Engineer are named processes.
  use Cabbage.Feature, async: false, file: "conductor-747.feature"

  import Phoenix.ConnTest
  import Phoenix.LiveViewTest
  import ConductorWeb.DisplayLoads, only: [loaded: 1, shown: 2]

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.FakeAISession
  alias Conductor.FakeReviewer
  alias Conductor.Inputs.BuildQueueReads
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.MeasuresPass
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.CommandJobs
  alias Conductor.Runtime.ObanUniqueJob
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.StateKeeper.Stops
  alias Conductor.Runtime.Storage.Stop
  alias Conductor.Test.CardText

  @endpoint ConductorWeb.Endpoint

  # Thu 2026-12-24, 8:00 AM EST: the Engineer pushes, and ends its turn 10 seconds later.
  @t0 ~U[2026-12-24 13:00:00Z]
  @turn_end 10

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    start_supervised!(FakeAISession)
    start_supervised!(FakeReviewer)
    {:ok, %{conn: build_conn()}}
  end

  defgiven ~r/^a Card in Build with an open ci-running Stop\z/, _, _ do
    {:ok, %{card: waiting_card()}}
  end

  # Scenario: A Comment comes while CI runs

  defwhen ~r/^the TechLead writes a Comment, and the Engineer answers it with no push\z/, _, %{
    card: card
  } do
    answer_comment(card, 120)
    :ok
  end

  defthen ~r/^the Card keeps its one ci-running Stop, from its first start\z/, _, %{card: card} do
    began = later(@turn_end)
    assert [%Stop{cause: "ci-running", began_at: ^began, ended_at: nil}] = stops(card)
    :ok
  end

  defthen ~r/^the Performance tray counts one CI round\z/, _, %{card: card, conn: conn} do
    view = merged_tray(card, conn)
    assert shown(view, "ci_rounds") == "1"
    # CI ended 600 seconds after the push, and the Stop started 10 seconds after it.
    assert shown(view, "ci_round_minutes") == "9.8min"
    :ok
  end

  # Scenario: Conductor runs a Command while CI runs

  # ObanUniqueJob keeps the Command, and no step runs it yet: it is in flight.
  defwhen ~r/^Conductor runs notify_engineer for the Card, within the acting budget\z/, _, %{
    card: card
  } do
    :ok =
      ObanUniqueJob.enqueue(
        %{command: :notify_engineer, card: card, fingerprint: "a000001", text: "Read the Card."},
        "A test of conductor#747 runs it."
      )

    assert [_job] = CommandJobs.of(card, "notify_engineer")
    for seconds <- [60, 300], do: StopsPass.run(later(seconds))
    assert %{acting: %{command: "notify_engineer"}} = lane(card)
    :ok
  end

  defthen ~r/^the Card keeps its one ci-running Stop\z/, _, %{card: card} do
    assert [%Stop{cause: "ci-running", ended_at: nil}] = stops(card)
    :ok
  end

  # Scenario: The Engineer pushes again

  defwhen ~r/^the Engineer pushes a new commit\z/, _, %{card: card} do
    hook(card, "UserPromptSubmit", 100)
    pass(card, 110)
    Twin.push(card, "a000002", "+ more", later(200))
    Twin.ci(card, "pending")
    pass(card, 210)
    hook(card, "Stop", 220)
    pass(card, 230)
    :ok
  end

  defthen ~r/^the Stop ends, and the wait on the new CI is a second Stop\z/, _, %{card: card} do
    {pushed, turn_end} = {later(200), later(220)}

    assert [
             %Stop{cause: "ci-running", ended_at: ^pushed, ended_by: "ci"},
             %Stop{cause: "ci-running", began_at: ^turn_end, ended_at: nil}
           ] = stops(card)

    :ok
  end

  defthen ~r/^the Performance tray counts two CI rounds\z/, _, %{card: card, conn: conn} do
    assert shown(merged_tray(card, conn), "ci_rounds") == "2"
    :ok
  end

  # Scenario: CI hangs, and Comments come

  defgiven ~r/^a ci-running Stop that is 29 minutes old, with a time budget of 30 minutes\z/,
           _,
           _ do
    card = waiting_card()
    pass(card, @turn_end + 29 * 60)
    assert [%Stop{cause: "ci-running", delayed_at: nil}] = stops(card)
    {:ok, %{card: card}}
  end

  defwhen ~r/^the Engineer answers a Comment with no push, and 2 minutes pass\z/, _, %{
    card: card
  } do
    asked = @turn_end + 29 * 60 + 10
    answer_comment(card, asked)
    pass(card, @turn_end + 31 * 60)
    :ok
  end

  defthen ~r/^the Stop is a Delay\z/, _, %{card: card} do
    assert [%Stop{cause: "ci-running", ended_at: nil, delayed_at: %DateTime{}}] = stops(card)
    :ok
  end

  # A Card in Build whose Engineer pushed at @t0 and ended its turn, and whose CI runs.
  defp waiting_card do
    card = Twin.add_card("ci-round-#{System.unique_integer([:positive])}")
    Twin.write_card(card, CardText.valid())
    Twin.move(card, "Build")
    Twin.open_pull_request(card, "a000001", ["lib/report.ex"], at: @t0)
    Twin.ci(card, "pending", @t0)
    :ok = FakeAISession.start(card, "The first prompt.")
    hook(card, "UserPromptSubmit", -60)
    hook(card, "Stop", @turn_end)
    pass(card, 20)
    began = later(@turn_end)
    assert [%Stop{cause: "ci-running", began_at: ^began, ended_at: nil}] = stops(card)
    card
  end

  # The TechLead's Comment reaches the Engineer `seconds` after @t0, and the Engineer answers it with no push. While it
  # works, the Progress page shows "CI" for the Card.
  defp answer_comment(card, seconds) do
    Twin.comment(card, "Which test proves it?", "tech-lead")
    hook(card, "UserPromptSubmit", seconds)
    pass(card, seconds + 5)
    assert %{cause: "ci-running"} = lane(card)
    hook(card, "Stop", seconds + 30)
    pass(card, seconds + 35)
  end

  # The Progress page after the CI of the newest commit ended 10 minutes after @t0, and the Owner merged the Card.
  defp merged_tray(card, conn) do
    Twin.ci(card, "success", later(600))
    pass(card, 600)
    Twin.owner_merges(card, later(700))
    pass(card, 705)
    MeasuresPass.run(later(3600))
    {:ok, view, _html} = live(conn, "/progress")
    _html = loaded(view)
    view
  end

  # The Sensors read `card`, Oban runs each Command they pick, then the Clock sends the time `seconds` after @t0.
  defp pass(card, seconds) do
    :ok = BoardActions.read_column(card)
    :ok = BuildQueueReads.read(card)
    Oban.drain_queue(queue: :default)
    :ok = StopsPass.run(later(seconds))
  end

  defp hook(card, name, seconds),
    do: HookPass.send(card, name, later(seconds), %{"prompt" => "Go on."})

  defp lane(card) do
    assert {:ok, %{lanes: lanes}} = StateKeeper.lanes()
    assert [lane] = for(%{card: ^card} = lane <- lanes, do: lane)
    lane
  end

  defp stops(card) do
    {:ok, stops} = Stops.of_card(card)
    stops
  end

  defp later(seconds), do: DateTime.add(@t0, seconds)
end
