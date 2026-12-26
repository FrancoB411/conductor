defmodule Conductor.Features.Conductor696Test do
  # dendral/conductor#696: Conductor merges a pull request only after the Card's Engineer ended the turn that read the
  # newest comment of a person, and the new copy of a Deploy starts a stopped code review again at once.
  #
  # Each scenario drives the real Gitea Adapter through the Gitea twin (test/support/adapters/git_host/gitea/twin.ex),
  # as conductor_652_test.exs does, with the test Engineer and the test Reviewer. The scenario of the Deploy runs the
  # real Lock and two Obans, one for each copy, as conductor_40_test.exs does.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config, and the StateKeeper and the
  # Lock are named processes.
  use Cabbage.Feature, async: false, file: "conductor-696.feature"

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.Adapters.GitHost.MarkerSignature
  alias Conductor.Adapters.Shell
  alias Conductor.BoardActions
  alias Conductor.Core.CodeReview.Comment
  alias Conductor.Core.Facts.Column
  alias Conductor.Core.Lifecycle.Checks.CommentAnswered
  alias Conductor.DeployWorld
  alias Conductor.FakeAISession
  alias Conductor.FakeReviewer
  alias Conductor.Inputs.BuildQueueReads
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.CommandJobs
  alias Conductor.Runtime.Deploy
  alias Conductor.Runtime.ObanUniqueJob.PutBack
  alias Conductor.Runtime.StateKeeper
  alias Conductor.StateKeeperReads
  alias Conductor.Test.CardText

  # A passed code review, as Conductor writes it on the Card (conductor#165).
  @passed_review %{rows: [], score: {"9", "None."}, round: 1, blocking: [], verdict: "pass"}

  # Tue 2026-12-22, 10:55 AM EST.
  @t0 ~U[2026-12-22 15:55:00Z]

  @words "waiting for the Engineer to act on a comment"

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    start_supervised!(FakeAISession)
    start_supervised!(FakeReviewer)
    :ok
  end

  # Scenario: The TechLead asks for one more push on a green pull request

  defgiven ~r/^a reversible Card whose pull request is green and passed its code review\z/,
           _,
           _ do
    {:ok, %{card: reviewed_card()}}
  end

  defgiven ~r/^its Engineer runs\z/, _, %{card: card} do
    start_engineer(card)
    # CI still runs at this read, so the Card does not merge before the comment comes.
    read(card)
    :ok
  end

  defwhen ~r/^the TechLead writes a new comment on the Card\z/, _, %{card: card} do
    ask_for_a_push(card)
    :ok
  end

  defthen ~r/^Conductor does not merge the pull request before the Engineer ends a turn that read the comment\z/,
          _,
          %{card: card} do
    # The Engineer still works on the turn before the comment.
    assert waits?(card)
    hook(card, "Stop", 10)
    run_waiting_commands()
    assert [{^card, notice}] = FakeAISession.notices()
    assert notice =~ "Push the four changes too."
    pass(card)
    assert waits?(card)

    # The Card says what the merge waits for, and no Stop alerts a person.
    assert Twin.descriptions(card)["conductor/CommentAnswered"] == @words
    {:ok, %{lanes: lanes}} = StateKeeper.lanes()
    assert %{words: @words, cause: nil} = Enum.find(lanes, &(&1.card == card))

    hook(card, "UserPromptSubmit", 12)
    pass(card)
    assert waits?(card)
    hook(card, "Stop", 60)
    pass(card)
    assert %{head: "a000001", merged: true} = Twin.pull_request(card)
    :ok
  end

  # Scenarios: The Engineer pushes after the comment, and: The comment needs no push

  defgiven ~r/^a merge that waits for the Engineer to act on a comment\z/, _, _ do
    card = reviewed_card()
    start_engineer(card)
    read(card)
    ask_for_a_push(card)
    hook(card, "Stop", 10)
    run_waiting_commands()
    assert [{^card, _notice}] = FakeAISession.notices()
    hook(card, "UserPromptSubmit", 12)
    assert waits?(card)
    {:ok, %{card: card}}
  end

  defwhen ~r/^the Engineer pushes a new commit and ends its turn\z/, _, %{card: card} do
    Twin.push(card, "a000002", "diff --git a/lib/b.ex b/lib/b.ex\n+x\n")
    hook(card, "Stop", 60)
    :ok
  end

  defthen ~r/^Conductor checks and merges the new commit, never the old one\z/, _, %{card: card} do
    # The end of the turn came before Conductor read the push: the GitHost refuses a merge of the old commit.
    pass(card)
    assert %{head: "a000002", merged: false} = Twin.pull_request(card)

    Twin.ci(card, "success")
    pass(card)
    pass(card)
    assert %{head: "a000002", merged: true} = Twin.pull_request(card)
    assert length(FakeReviewer.calls(card)) == 1
    :ok
  end

  defwhen ~r/^the Engineer reads the comment and ends its turn with no push\z/, _, %{card: card} do
    hook(card, "Stop", 60)
    pass(card)
    :ok
  end

  defthen ~r/^Conductor merges the pull request\z/, _, %{card: card} do
    assert %{head: "a000001", merged: true} = Twin.pull_request(card)
    :ok
  end

  # Scenario: No Engineer runs

  defgiven ~r/^a green Card with a new comment and no running Engineer\z/, _, _ do
    card = reviewed_card()
    start_engineer(card)
    read(card)
    :ok = FakeAISession.stop(card)
    :ok = StopsPass.run(DateTime.add(@t0, 5))
    comment(card)
    {:ok, %{card: card}}
  end

  defwhen ~r/^the walk reaches the merge\z/, _, %{card: card} do
    pass(card)
    :ok
  end

  # Scenario: A Deploy stops a code review

  defgiven ~r/^a code review that runs in the old copy\z/, _, _ do
    tmp = Path.join(System.tmp_dir!(), "conductor-696-#{System.unique_integer([:positive])}")
    File.mkdir_p!(tmp)
    on_exit(fn -> File.rm_rf!(tmp) end)
    world = DeployWorld.home(tmp)
    blue = DeployWorld.hold_lock(world, "blue", world.a)

    card = green_card()
    # The test Reviewer gives no answer, so the review runs until its copy stops.
    :sys.suspend(FakeReviewer)
    read(card)
    start_supervised!({Oban, oban(:blue, shutdown_grace_period: 100)}, id: :blue)
    DeployWorld.eventually(fn -> state(card) == "executing" end, "the review never ran")
    {:ok, %{card: card, world: world, blue: blue}}
  end

  defwhen ~r/^a Deploy hands the work over to the new copy\z/, _, %{world: world, blue: blue} do
    DeployWorld.configure(world, "green")

    # The work of the new copy, in the order of the app: the jobs go back to the queue, then Oban starts. Lifeline
    # keeps the times of the app, so it puts back no job in this test.
    work = [PutBack, {Oban, oban(:green, [])}]
    start_supervised!(Deploy.Supervisor.child_spec(work: work, stop: fn _code -> :ok end))
    :ok = stop_supervised(:blue)
    :sys.resume(FakeReviewer)
    :ok = Shell.unlock(blue)
    DeployWorld.eventually(fn -> DeployWorld.lock_status() == :holding end, "no lock")
    :ok
  end

  defthen ~r/^the new copy starts the review of that commit again as soon as it takes the lock\z/,
          _,
          %{card: card} do
    DeployWorld.eventually(fn -> state(card) == "completed" end, "the review did not run again")
    :ok
  end

  defthen ~r/^the Card gets one result for that commit from that request\z/, _, %{card: card} do
    {:ok, comments} = Gitea.comments(card)
    assert [%{commit: "a000001", verdict: "pass"}] = Comment.reviews(card, comments)
    assert [_job] = CommandJobs.of(card, "review_code")
    :ok
  end

  # A reversible Card in Build with an open pull request at `a000001`, with green CI and no code review yet.
  defp green_card do
    card = Twin.add_card("comment-#{System.unique_integer([:positive])}")
    Twin.write_card(card, CardText.valid())
    Twin.move(card, "Build")
    Twin.open_pull_request(card, "a000001", ["lib/report.ex"])
    Twin.ci(card, "success")
    card
  end

  # The same Card whose code review passed, and whose CI runs once more.
  defp reviewed_card do
    card = green_card()

    :ok =
      Gitea.add_comment(
        card,
        MarkerSignature.sign(card, Comment.text(@passed_review, "a000001", "v1:inputs"))
      )

    Twin.ci(card, "pending")
    card
  end

  defp start_engineer(card) do
    :ok = FakeAISession.start(card, "The first prompt.")
    hook(card, "UserPromptSubmit", 0)
  end

  defp ask_for_a_push(card) do
    comment(card)
    pass(card)
  end

  # The TechLead's comment and the green CI, which one read of the Card finds.
  defp comment(card) do
    Twin.comment(card, "Push the four changes too.", "tech-lead")
    Twin.ci(card, "success")
  end

  # The Sensors read `card`: its column, then its Facts and the Build order.
  defp read(card) do
    {:ok, column} = Gitea.column(card)
    :ok = StateKeeper.update(%Column{card: card, column: column})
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
    do: HookPass.send(card, name, DateTime.add(@t0, seconds), %{"prompt" => "Go."})

  defp waits?(card) do
    assert CommandJobs.of(card, "merge_pull_request") == []

    StateKeeperReads.walk(card).check == CommentAnswered and
      not Twin.pull_request(card).merged
  end

  defp oban(copy, more) do
    Application.fetch_env!(:conductor, Oban)
    |> Keyword.merge(name: {__MODULE__, copy}, queues: [default: 1], testing: :disabled)
    |> Keyword.merge(more)
  end

  defp state(card) do
    case CommandJobs.of(card, "review_code") do
      [job] -> job.state
      _none -> nil
    end
  end
end
