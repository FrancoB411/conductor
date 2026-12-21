defmodule Conductor.Features.Conductor37Test do
  # dendral/conductor#37: Conductor remembers its Cards across a restart: the StateKeeper saves the Facts of each open
  # Card in the card_states table, and reads them back when it starts.
  # Each restart stops and starts the StateKeeper of the app, as conductor_20_test.exs does. The StateKeeper reads the
  # rows of the shared sandbox, so it reads the rows of this test only.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes, and the StateKeeper and
  # ObanUniqueJob write to the shared sandbox.
  use Cabbage.Feature, async: false, file: "conductor-37.feature"

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.Core.CodeReview.Comment
  alias Conductor.FakeAISession
  alias Conductor.Inputs.Sensors.Board
  alias Conductor.Runtime.EventBus
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.StateKeeperReads

  # A passed code review, as Conductor writes it on the Card (conductor#165).
  @passed_review %{rows: [], score: {"9", "None."}, round: 1, blocking: [], verdict: "pass"}

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    BoardActions.start_board()
  end

  # Scenario: The StateKeeper knows each Card after a restart

  defgiven ~r/^a Card in Review with an open pull request whose CI passed\z/, _, %{card: card} do
    in_review(card)
    {:ok, %{facts: StateKeeperReads.facts(card)}}
  end

  defwhen ~r/^Conductor restarts\z/, _, _ do
    stop()
    start()
    :ok
  end

  defthen ~r/^the StateKeeper gives the Card's Facts and Stage before the next reconcile\z/,
          _,
          %{card: card, facts: facts} do
    # The approval lives on the Card, and the GitHost Sensor reads it again at the next read (conductor#543). Until
    # then, the StateKeeper approves the Card from its saved column and text. The code review lives on the Card too,
    # and is unread until that read (conductor#630): the Card keeps the Stage of its column.
    approval = [:approved, :approval_marker, :withdrawn, :code_review, :review_unread]
    restarted = StateKeeperReads.facts(card)
    assert Map.drop(restarted, approval) == Map.drop(facts, approval)
    assert Map.has_key?(restarted, :approved)
    assert StateKeeperReads.stage(card) == :review
  end

  # Scenario: A restart publishes no Event for a Card that did not change

  defgiven ~r/^a Card whose Facts did not change while Conductor was down\z/, _, %{card: card} do
    # A Card in Build with no pull request: its walk picks the start of an Engineer, which the reconcile runs.
    Fake.move(card, "Build")
    reconcile()
    assert FakeAISession.starts() == [card]
    :ok
  end

  defwhen ~r/^Conductor restarts and the next reconcile reads the same Facts\z/, _, _ do
    stop()
    start()
    StateKeeperReads.subscribe_to_events()
    :ok = Board.read_all()
    :ok
  end

  defthen ~r/^the StateKeeper publishes no Event for the Card, and no Command is picked\z/,
          _,
          %{card: card} do
    refute_received {:event, %{card: ^card}}
    # The CommandPicker picks only from an Event, so ObanUniqueJob holds no new Command.
    assert %{success: 0, failure: 0} = run_commands()
    assert FakeAISession.starts() == [card]
  end

  # Scenario: A Card that changed while Conductor was down

  defgiven ~r/^a Card whose pull request got a new commit while Conductor was down\z/,
           _,
           %{card: card} do
    in_review(card)
    stop()
    Fake.open_pull_request(card, "c0ffee2")
    start()
    :ok
  end

  defwhen ~r/^the next reconcile reads the new commit\z/, _, _ do
    StateKeeperReads.subscribe_to_events()
    :ok = Board.read_all()
    :ok
  end

  defthen ~r/^the StateKeeper publishes one Event for the Card\z/, _, %{card: card} do
    # The new commit has no CI result yet, so the walk stops in Build.
    assert_received {:event, %{card: ^card, stage: :build}}
    refute_received {:event, %{card: ^card}}
  end

  # Scenario: The StateKeeper starts with no saved Facts

  defgiven ~r/^no saved Facts\z/, _, %{card: card} do
    stop()
    Repo.delete_all("card_states")
    # A Card in a column that the Board Sensor reads.
    Fake.move(card, "Review")
    :ok
  end

  defwhen ~r/^Conductor starts\z/, _, _ do
    start()
    :ok
  end

  defthen ~r/^the StateKeeper starts empty and records each Card at the next reconcile, as today\z/,
          _,
          %{card: card} do
    assert StateKeeperReads.facts(card) == %{}
    reconcile()
    assert StateKeeperReads.facts(card).column == "Review"
  end

  defp in_review(card) do
    Fake.move(card, "Review")
    Fake.open_pull_request(card, "c0ffee1")
    Fake.ci_passed(card)

    # A Card in Review passed the code review of its newest commit (conductor#630): the review comes before Review.
    :ok = Fake.add_comment(card, Comment.text(@passed_review, "c0ffee1", "v1:inputs"))
    :ok = Board.read_all()
    assert StateKeeperReads.stage(card) == :review
  end

  defp stop, do: :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)

  defp start, do: {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)

  # One run of the board reconcile, then the Commands it picked.
  defp reconcile do
    :ok = Board.read_all()
    run_commands()
  end

  # ObanUniqueJob runs each Command it holds (Oban runs no queue in the tests: config/test.exs).
  defp run_commands, do: Oban.drain_queue(queue: :default)
end
