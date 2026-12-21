defmodule Conductor.Features.Conductor84Test do
  # dendral/conductor#84: the Owner approves a Card in two places only, the move into Build and the merge of an
  # Irreversible Card. The steps drive the real Gitea Adapter through the Gitea twin (test/support/adapters/git_host/gitea/twin.ex).
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config, and the StateKeeper is a
  # named process.
  use Cabbage.Feature, async: false, file: "conductor-84.feature"

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.Inputs.Sensors
  alias Conductor.StateKeeperReads
  alias Conductor.Test.ApprovalComments
  alias Conductor.Test.CardText

  # The Card's text as the TechLead writes it: its Story, and an Implementation Plan that names one locked file.
  # A Card whose text passes SpecValid (conductor#199): the text of `CardText.valid/1` with this Story.
  @story """
  Feature: The Owner reads the guide
    Scenario: The guide names the rule
      Given the guide
      When the Owner reads it
      Then the Owner sees the rule
  """
  @text CardText.valid(
          story: @story,
          put: %{
            "Implementation Plan" => "Change `PHOENIX.md`: the rule moves into the guide."
          }
        )

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    start_supervised!(Conductor.FakeAISession)
    :ok
  end

  # Scenario: The move into Build approves the Card as it stands

  defgiven ~r/^a Card with its text, its Reversible or Irreversible label and its locked files\z/,
           _,
           _ do
    # A reversible Card: no Irreversible label. Its text names the locked file that its pull request changes.
    card = new_card()
    {:ok, %{card: card}}
  end

  defwhen ~r/^the Owner moves it into Build\z/, _, %{card: card} do
    Twin.move(card, "Build")
    tick(card)
    Twin.open_pull_request(card, "c0ffee1", ["PHOENIX.md", "lib/conductor.ex"])
    Twin.ci(card, "success")

    # Three ticks: the move into Review with the code review, the merge, and the move into Done (conductor#165).
    tick(card)
    tick(card)
    tick(card)
    :ok
  end

  defthen ~r/^the Card runs to its merge with no other approval\z/, _, %{card: card} do
    assert %{merged: true} = Twin.pull_request(card)
    assert StateKeeperReads.stage(card) == :done
    assert Twin.column(card) == "Done"
    # Nothing changed since the move, so Conductor wrote nothing on the Card but its code review.
    assert changes(card) == []
  end

  # Scenario: A change of an approved input is reported, and the Card goes on

  defgiven ~r/^a Card that the Owner moved into Build\z/, _, _ do
    card = new_card()
    Twin.move(card, "Build")
    tick(card)
    assert StateKeeperReads.stage(card) == :build
    {:ok, %{card: card}}
  end

  defwhen ~r/^its Story, its label or its locked files change\z/, _, %{card: card} do
    Twin.write_card(card, String.replace(@text, "reads the guide", "reads the decision log"))
    Twin.label(card, "change/irreversible")
    # The pull request changes a locked file that the Card did not name at the move.
    Twin.open_pull_request(card, "c0ffee1", ["PHOENIX.md", "AGENTS.md"])
    Twin.ci(card, "success")
    tick(card)
    tick(card)
    :ok
  end

  defthen ~r/^Conductor writes on the Card what changed, and the Card goes on\z/, _, %{card: card} do
    comments = changes(card)
    assert length(comments) == 3
    assert Enum.count(comments, &(&1 =~ "The Story of this Card changed")) == 1
    assert Enum.count(comments, &(&1 =~ "The Irreversible label came onto this Card")) == 1
    assert Enum.count(comments, &(&1 =~ "the locked file `AGENTS.md`")) == 1

    # The Card went on to its merge, where it now waits on the Owner's grant of the merge (conductor#652): in Build,
    # before MasterCurrent.
    assert StateKeeperReads.stage(card) == :build

    assert StateKeeperReads.results(card)[Conductor.Core.Lifecycle.Checks.Reversible].result ==
             :wait

    {:ok, %{comments: comments}}
  end

  defthen ~r/^the Owner stops the Card if he wants, by a move back to Draft\z/, _, %{
    comments: comments
  } do
    assert Enum.all?(comments, &(&1 =~ "The Owner stops the Card with a move back to Draft."))

    # A reversible Card whose Story changes after the move: Conductor writes the comment, and the Owner stops the Card.
    stopped = new_card()
    Twin.move(stopped, "Build")
    tick(stopped)
    Twin.write_card(stopped, String.replace(@text, "reads the guide", "reads the decision log"))
    Twin.open_pull_request(stopped, "c0ffee2", ["lib/conductor.ex"])
    tick(stopped)
    assert [comment] = changes(stopped)
    assert comment =~ "The Story of this Card changed"

    Twin.move(stopped, "Draft")
    Twin.ci(stopped, "success")
    # Two ticks of the Poller: the Board Sensor reads Build, Review and the Cards that left them.
    poll()
    poll()

    assert %{merged: false} = Twin.pull_request(stopped)
    assert Twin.column(stopped) == "Draft"
  end

  defthen ~r/^a change of the label to Irreversible makes the Card wait on the Owner's merge\z/,
          _,
          %{card: card, comments: comments} do
    assert %{merged: false} = Twin.pull_request(card)
    label = Enum.find(comments, &(&1 =~ "The Irreversible label came onto this Card"))
    assert label =~ "The Card waits on the Owner's merge."
  end

  # Scenario: The Owner merges an irreversible Card

  defgiven ~r/^an Irreversible Card with green CI\z/, _, _ do
    irreversible = new_card()
    Twin.label(irreversible, "change/irreversible")
    reversible = new_card()

    for card <- [irreversible, reversible] do
      Twin.move(card, "Build")
      tick(card)
      Twin.open_pull_request(card, "c0ffee1", ["lib/conductor.ex"])
      Twin.ci(card, "success")
    end

    {:ok, %{card: irreversible, reversible: reversible}}
  end

  defwhen ~r/^the Card reaches the merge\z/, _, %{card: card, reversible: reversible} do
    for card <- [card, reversible] do
      tick(card)
      tick(card)
      tick(card)
    end

    :ok
  end

  defthen ~r/^the Card waits on the Owner's merge\z/, _, %{card: card} do
    assert %{merged: false} = Twin.pull_request(card)

    # It waits in Build, before MasterCurrent, on the Owner's grant of its merge (conductor#652).
    assert StateKeeperReads.stage(card) == :build

    assert StateKeeperReads.results(card)[Conductor.Core.Lifecycle.Checks.Reversible].result ==
             :wait

    # The Owner merges; Conductor then moves the Card into Done.
    Twin.owner_merges(card)
    tick(card)
    assert StateKeeperReads.stage(card) == :done
    assert Twin.column(card) == "Done"
    # The label was on the Card at the move, so Conductor wrote nothing on it but its code review.
    assert changes(card) == []
  end

  defthen ~r/^a reversible Card, whose merge the Owner's move into Build authorized, is merged by Conductor when its checks pass\z/,
          _,
          %{reversible: reversible} do
    assert %{merged: true} = Twin.pull_request(reversible)
    assert StateKeeperReads.stage(reversible) == :done
  end

  # A Card of its own repository with @text, since the StateKeeper keeps the Cards of every test by name.
  defp new_card do
    card = Twin.add_card("approvals-#{System.unique_integer([:positive])}")
    Twin.write_card(card, @text)
    card
  end

  # The comments that Conductor wrote on the Card, but its code reviews (conductor#165) and its approval comment
  # (conductor#543).
  defp changes(card),
    do:
      card
      |> Twin.comments()
      |> ApprovalComments.others()
      |> Enum.reject(&(&1 =~ "<!-- code-review "))

  # One tick of the Poller as in production: the Board Sensor reads the Cards of Build and Review, and those that left.
  defp poll do
    :ok = Sensors.Board.read_all()
    Oban.drain_queue(queue: :default)
  end

  # One tick of the Poller for one Card: each Sensor reads it, and ObanUniqueJob runs each Command picked.
  defp tick(card) do
    :ok = BoardActions.read_column(card)
    :ok = Sensors.GitHost.read(card)
    Oban.drain_queue(queue: :default)
  end
end
