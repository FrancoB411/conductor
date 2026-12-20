defmodule Conductor.Features.Conductor543Test do
  # dendral/conductor#543: Conductor writes the approval of each move into Build, and the key of each reported change,
  # in its marker comments on the Card, and reads both back from there. So a restart neither hides a change nor reports
  # it twice. The steps drive the real Gitea Adapter through the Gitea twin, as the test of conductor#84 does.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config, and restart the
  # StateKeeper, a named process.
  use Cabbage.Feature, async: false, file: "conductor-543.feature"

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.Inputs.Sensors
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.Storage.CardState
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.Test.CardText

  @story """
  Feature: The Owner reads the guide
    Scenario: The guide names the rule
      Given the guide
      When the Owner reads it
      Then the Owner sees the rule
  """
  # A Card whose text passes SpecValid (conductor#199), and whose Implementation Plan names one locked file.
  @text CardText.valid(
          story: @story,
          put: %{"Implementation Plan" => "Change `PHOENIX.md`: the rule moves into the guide."}
        )
  @edited String.replace(@text, "reads the guide", "reads the decision log")

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    start_supervised!(Conductor.FakeAISession)
    :ok
  end

  # Scenario: The move into Build writes the approval

  defgiven ~r/^the Owner moves a Card into Build\z/, _, _ do
    card = new_card()
    Twin.move(card, "Build")
    {:ok, %{card: card}}
  end

  defwhen ~r/^the GitHost Sensor reads the Card\z/, _, %{card: card} do
    # The first read writes the approval; the second reads it back and writes nothing more.
    tick(card)
    tick(card)
    :ok
  end

  defthen ~r/^the Card has one approval comment of Conductor that names the move, the Story, the label and the locked files named\z/,
          _,
          %{card: card} do
    assert [approval] = approvals(card)
    assert approval =~ "the Owner moved this Card into Build"
    assert approval =~ ~r/ story=[0-9a-f]{12} /
    assert approval =~ "label=reversible"
    assert approval =~ "named=PHOENIX.md"
    assert approval =~ "Reversible"
    assert approval =~ "`PHOENIX.md`"
    assert changes(card) == []
  end

  # Scenario: A restart after a reported change

  defgiven ~r/^a Card in Build whose Story changed after the move, and Conductor wrote the change comment\z/,
           _,
           _ do
    card = in_build()
    Twin.write_card(card, @edited)
    tick(card)
    assert [story] = changes(card)
    assert story =~ "The Story of this Card changed"
    {:ok, %{card: card}}
  end

  defwhen ~r/^Conductor starts empty and reads the Card\z/, _, %{card: card} do
    empty_start()
    tick(card)
    tick(card)
    :ok
  end

  defthen ~r/^Conductor writes no second change comment\z/, _, %{card: card} do
    assert [_story] = changes(card)
    assert [_approval] = approvals(card)
  end

  # Scenario: A change while Conductor was down

  defgiven ~r/^a Card in Build with an approval comment, and the Owner changed its label while Conductor was down\z/,
           _,
           _ do
    card = in_build()
    assert [_approval] = approvals(card)
    stop()
    Twin.label(card, "change/irreversible")
    {:ok, %{card: card}}
  end

  defthen ~r/^Conductor writes one change comment for the label\z/, _, %{card: card} do
    assert [label] = changes(card)
    assert label =~ "The Irreversible label came onto this Card"
    assert [_approval] = approvals(card)
  end

  # Scenario: A second move into Build

  defgiven ~r/^a Card that went back to Draft and the Owner moved it into Build again\z/, _, _ do
    card = in_build()
    # The Story changes after the first move: one change comment.
    Twin.write_card(card, @edited)
    tick(card)
    assert [_story] = changes(card)

    Twin.move(card, "Draft")
    tick(card)
    Twin.move(card, "Build")
    {:ok, %{card: card}}
  end

  defthen ~r/^Conductor compares the Card with the approval of the second move only\z/,
          _,
          %{card: card} do
    # The second move approved the edited Story: two approval comments, and still one change comment.
    assert [first, second] = approvals(card)
    assert first =~ "key=approved:1 "
    assert second =~ "key=approved:2 "
    assert [_story] = changes(card)

    # The Story the first move approved is a change of the second approval.
    Twin.write_card(card, @text)
    tick(card)
    tick(card)
    assert [_first_story, back] = changes(card)
    assert back =~ "The Story of this Card changed"
  end

  # Scenario: A Deploy hands over while a Card is in Build

  defgiven ~r/^a Card in Build with an approval comment and one change comment\z/, _, _ do
    card = in_build()
    Twin.label(card, "change/irreversible")
    tick(card)
    tick(card)
    assert [_approval] = approvals(card)
    assert [_label] = changes(card)
    {:ok, %{card: card}}
  end

  defwhen ~r/^the standby takes the Lock and reads the Card\z/, _, %{card: card} do
    # The standby runs on the one database: its StateKeeper starts from the saved rows and the same job queue.
    restart()
    tick(card)
    tick(card)
    :ok
  end

  defthen ~r/^Conductor writes no second approval comment and no second change comment\z/,
          _,
          %{card: card} do
    assert [_approval] = approvals(card)
    assert [_label] = changes(card)
  end

  # A Card of its own repository with @text, since the StateKeeper keeps the Cards of every test by name.
  defp new_card do
    card = Twin.add_card("approval-markers-#{System.unique_integer([:positive])}")
    Twin.write_card(card, @text)
    card
  end

  # A Card that the Owner moved into Build, whose approval comment Conductor wrote and read back.
  defp in_build do
    card = new_card()
    Twin.move(card, "Build")
    tick(card)
    tick(card)
    card
  end

  # The approval comments of Conductor on the Card, oldest first.
  defp approvals(card),
    do: Enum.filter(Twin.comments(card), &(&1 =~ "<!-- approved-input-changed input=approved "))

  # The comments of Conductor on the Card that report a change of an approved input, oldest first.
  defp changes(card),
    do:
      card
      |> Twin.comments()
      |> Enum.filter(&(&1 =~ "<!-- approved-input-changed "))
      |> Enum.reject(&(&1 =~ "input=approved "))

  # Conductor stops. Its next start is empty: no saved row of a Card, and no job of a Command.
  defp stop do
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    Repo.delete_all(CardState)
    Repo.delete_all(Oban.Job)
    :ok
  end

  defp empty_start do
    stop()
    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)
    :ok
  end

  # A restart that keeps the saved rows and the job queue, as the standby of a Deploy finds them.
  defp restart do
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)
    :ok
  end

  # One tick of the Poller for one Card: each Sensor reads it, and ObanUniqueJob runs each Command picked.
  defp tick(card) do
    :ok = BoardActions.read_column(card)
    :ok = Sensors.GitHost.read(card)
    Oban.drain_queue(queue: :default)
  end
end
