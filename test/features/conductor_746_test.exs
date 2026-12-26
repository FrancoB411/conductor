defmodule Conductor.Features.Conductor746Test do
  # dendral/conductor#746: a turn that ends on an API error, such as a rate limit, stops the Card for the TechLead.
  # Before it, the Engineer stayed "Working", with no Stop, and each notice to it waited for ever.
  # The steps record each StopFailure through the EngineerState Sensor, from the real input of Claude Code
  # (test/fixtures/hooks/stop_failure_rate_limit.json), and read the Card through the Gitea twin, as
  # conductor_696_test.exs does.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the test changes the app's config, and the StateKeeper and the test Engineer are named processes.
  use Cabbage.Feature, async: false, file: "conductor-746.feature"

  import Phoenix.ConnTest, only: [build_conn: 0]
  import Conductor.Test.APIRequests, only: [tech_lead_to_do: 2]

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.Adapters.GitHost.MarkerSignature
  alias Conductor.BoardActions
  alias Conductor.Core.CodeReview.Comment
  alias Conductor.Core.Lifecycle.Checks.CommentAnswered
  alias Conductor.Core.Stops, as: CoreStops
  alias Conductor.FakeAISession
  alias Conductor.FakeReviewer
  alias Conductor.Inputs.BuildQueueReads
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.CommandJobs
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.StateKeeper.Stops
  alias Conductor.Runtime.Storage.Stop
  alias Conductor.StateKeeperReads
  alias Conductor.Test.CardText

  # Thu 2026-12-24, 8:00 AM EST.
  @t0 ~U[2026-12-24 13:00:00Z]

  @passed_review %{rows: [], score: {"9", "None."}, round: 1, blocking: [], verdict: "pass"}

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    start_supervised!(FakeAISession)
    start_supervised!(FakeReviewer)
    :ok
  end

  # Scenarios: The turn of an Engineer ends on a rate limit, and: The session loses its login

  defgiven ~r/^a Card in Build whose Engineer works\z/, _, _ do
    {:ok, %{card: working_card()}}
  end

  defwhen ~r/^(?:its|the) turn ends with the error (?<error>\w+)\z/, %{error: error}, %{
    card: card
  } do
    fail_turn(card, error, 20)
    :ok
  end

  defthen ~r/^the TechLead's to-do list names the Card and the error rate_limit\z/, _, %{
    card: card
  } do
    assert %Stop{cause: "tech-lead-decision", began_at: began} = open_stop(card)
    assert began == later(20)
    assert [%{"cause" => "tech-lead-decision", "text" => text}] = to_do(card)
    assert text =~ "The turn ended on the error rate_limit. API Error: Request rejected (429)"
    :ok
  end

  defthen ~r/^the Card has the Stop "logged out", as today\z/, _, %{card: card} do
    assert %Stop{cause: "logged-out", began_at: began} = open_stop(card)
    assert began == later(20)
    assert CoreStops.words("logged-out") == "logged out"
    :ok
  end

  # Scenario: The Engineer gets a new prompt

  defgiven ~r/^a Card on the TechLead's to-do list because of an API error\z/, _, _ do
    card = working_card()
    fail_turn(card, "rate_limit", 20)
    assert [%{"cause" => "tech-lead-decision"}] = to_do(card)
    {:ok, %{card: card}}
  end

  defwhen ~r/^someone types a prompt into the session of its Engineer\z/, _, %{card: card} do
    hook(card, "UserPromptSubmit", 60)
    read(card)
    :ok = StopsPass.run(later(70))
    :ok
  end

  defthen ~r/^the Stop of the Card ends, and the Engineer works\z/, _, %{card: card} do
    assert open_stop(card) == nil
    assert %Stop{ended_at: ended, ended_by: "owner"} = List.last(stops(card))
    assert ended == later(60)
    assert to_do(card) == []

    {:ok, %{lanes: lanes}} = StateKeeper.lanes()
    assert %{words: "working", cause: nil} = Enum.find(lanes, &(&1.card == card))
    :ok
  end

  # Scenario: A notice waits for the Engineer

  defgiven ~r/^a Comment that waits for the end of the Engineer's turn\z/, _, _ do
    card = reviewed_card()
    ask_for_a_push(card)
    run_waiting_commands()
    assert FakeAISession.notices() == []
    {:ok, %{card: card}}
  end

  defthen ~r/^Conductor types the Comment into the session\z/, _, %{card: card} do
    run_waiting_commands()
    assert [{^card, notice}] = FakeAISession.notices()
    assert notice =~ "Push the four changes too."
    :ok
  end

  # Scenario: The error comes before the answer to a Comment

  defgiven ~r/^an Engineer that reads a Comment in its turn\z/, _, _ do
    card = reviewed_card()
    ask_for_a_push(card)
    hook(card, "Stop", 10)
    run_waiting_commands()
    assert [{^card, _notice}] = FakeAISession.notices()
    hook(card, "UserPromptSubmit", 12)
    {:ok, %{card: card}}
  end

  defthen ~r/^the Comment still counts as unanswered, and Conductor does not merge the pull request\z/,
          _,
          %{card: card} do
    pass(card)
    assert StateKeeperReads.walk(card).check == CommentAnswered
    assert CommandJobs.of(card, "merge_pull_request") == []
    refute Twin.pull_request(card).merged

    # The next turn that ends with a real Stop answers it.
    hook(card, "UserPromptSubmit", 60)
    hook(card, "Stop", 90)
    pass(card)
    assert Twin.pull_request(card).merged
    :ok
  end

  # A Card in Build with no pull request, whose Engineer works on its first prompt.
  defp working_card do
    card = new_card()
    start_engineer(card)
    pass(card)
    card
  end

  # A Card in Build whose pull request passed its code review, whose CI runs once more, and whose Engineer works.
  defp reviewed_card do
    card = new_card()
    Twin.open_pull_request(card, "a000001", ["lib/report.ex"])

    :ok =
      Gitea.add_comment(
        card,
        MarkerSignature.sign(card, Comment.text(@passed_review, "a000001", "v1:inputs"))
      )

    Twin.ci(card, "pending")
    start_engineer(card)
    read(card)
    card
  end

  defp new_card do
    card = Twin.add_card("api-error-#{System.unique_integer([:positive])}")
    Twin.write_card(card, CardText.valid())
    Twin.move(card, "Build")
    card
  end

  defp start_engineer(card) do
    :ok = FakeAISession.start(card, "The first prompt.")
    hook(card, "UserPromptSubmit", 0)
  end

  # The TechLead's comment and the green CI, which one read of the Card finds.
  defp ask_for_a_push(card) do
    Twin.comment(card, "Push the four changes too.", "tech-lead")
    Twin.ci(card, "success")
    pass(card)
  end

  # The turn of the Engineer of `card` ends on `error`, with the real input of Claude Code. The next read of the Card
  # and the next Clock Fact start the Stop.
  defp fail_turn(card, error, seconds) do
    input =
      "test/fixtures/hooks/stop_failure_rate_limit.json"
      |> File.read!()
      |> Jason.decode!()
      |> Map.fetch!("input")

    HookPass.send(card, "StopFailure", later(seconds), Map.put(input, "error", error))
    read(card)
    :ok = StopsPass.run(later(seconds + 5))
  end

  # The Sensors read `card`: its column, then its Facts and the Build order.
  defp read(card) do
    :ok = BoardActions.read_column(card)
    :ok = BuildQueueReads.read(card)
  end

  # One Poller pass over `card`, and each Command that it picks.
  defp pass(card) do
    read(card)
    Oban.drain_queue(queue: :default)
    :ok
  end

  defp run_waiting_commands, do: Oban.drain_queue(queue: :default, with_scheduled: true)

  defp hook(card, name, seconds),
    do: HookPass.send(card, name, later(seconds), %{"prompt" => "Go on."})

  defp to_do(card), do: tech_lead_to_do(build_conn(), card)

  defp stops(card) do
    {:ok, stops} = Stops.of_card(card)
    stops
  end

  defp open_stop(card), do: Enum.find(stops(card), &(&1.ended_at == nil))

  defp later(seconds), do: DateTime.add(@t0, seconds)
end
