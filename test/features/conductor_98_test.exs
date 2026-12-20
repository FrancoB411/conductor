defmodule Conductor.Features.Conductor98Test do
  # dendral/conductor#98: a move back to Draft withdraws the Owner's approval. The steps drive the real Poller and the
  # real Board Sensor, with the real Gitea Adapter, through the Gitea twin (test/support/adapters/git_host/gitea/twin.ex).
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config, and the StateKeeper is a
  # named process.
  use Cabbage.Feature, async: false, file: "conductor-98.feature"

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.Core.Approval
  alias Conductor.Core.Facts.Card
  alias Conductor.Inputs.Sensors.Board
  alias Conductor.Runtime.Poller
  alias Conductor.StateKeeperReads
  alias Conductor.Test.ApprovalComments
  alias Conductor.Test.CardText

  # The Card's text as the TechLead writes it: its Story.
  # A Card whose text passes SpecValid (conductor#199): the text of `CardText.valid/1` with this Story.
  @story """
  Feature: The Owner reads the guide
    Scenario: The guide names the rule
      Given the guide
      When the Owner reads it
      Then the Owner sees the rule
  """
  @text CardText.valid(story: @story)

  # The same Card after the TechLead's edit in Draft: a new Story.
  @edited String.replace(@text, "reads the guide", "reads the decision log")

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    host = Application.fetch_env!(:conductor, :git_host)
    Application.put_env(:conductor, :git_host, Gitea)
    on_exit(fn -> Application.put_env(:conductor, :git_host, host) end)
    start_supervised!(Conductor.FakeAISession)

    # The Poller as the app starts it, with the board reconcile; manual, so the test ticks it.
    start_supervised!(
      Poller.child_spec(run: &Board.read_all/0, every: 10_000, mode: :manual, name: __MODULE__)
    )

    card = Twin.add_card("withdraw-#{System.unique_integer([:positive])}")
    Twin.write_card(card, @text)
    {:ok, %{card: card}}
  end

  # Scenario: A Card moved back to Draft loses its approval

  defgiven ~r/^a Card in Build with an approved copy\z/, _, %{card: card} do
    Twin.move(card, "Build")
    tick()
    assert %{column: "Build", approved: %{story: story}} = StateKeeperReads.facts(card)
    assert story == story(card, @text)
    :ok
  end

  defwhen ~r/^the Owner moves the Card to Draft\z/, _, %{card: card} do
    Twin.move(card, "Draft")
    tick()
    :ok
  end

  defthen ~r/^the Board Sensor reports the Card in Draft, and the StateKeeper drops the approved copy\z/,
          _,
          %{card: card} do
    facts = StateKeeperReads.facts(card)
    assert facts.column == "Draft"
    refute Map.has_key?(facts, :approved)
    assert StateKeeperReads.stage(card) == :draft
  end

  # Scenario: The next move approves the Card as it then stands

  defgiven ~r/^a Card that the Owner moved back to Draft and the TechLead then edited\z/,
           _,
           %{card: card} do
    Twin.move(card, "Build")
    tick()
    Twin.move(card, "Draft")
    tick()
    Twin.write_card(card, @edited)
    tick()
    :ok
  end

  defwhen ~r/^the Owner moves it into Build again\z/, _, %{card: card} do
    Twin.move(card, "Build")
    tick()
    tick()
    :ok
  end

  defthen ~r/^Conductor approves the edited Card, and writes no "changed after the move" comment for the edit\z/,
          _,
          %{card: card} do
    assert %{column: "Build", approved: %{story: story}} = StateKeeperReads.facts(card)
    assert story == story(card, @edited)
    assert StateKeeperReads.stage(card) == :build

    # Conductor wrote one approval comment for each move into Build, and no other comment (conductor#543).
    assert ApprovalComments.others(Twin.comments(card)) == []
    assert length(Twin.comments(card)) == 2
  end

  # The digest of the Story of `body` that a move into Build approves (conductor#543).
  defp story(card, body),
    do: Approval.approve(%{column: "Build", card: %Card{card: card, body: body}}).approved.story

  # One tick of the Poller, then ObanUniqueJob runs each Command picked (Oban runs no queue in the tests).
  defp tick do
    assert Periodic.Test.sync_tick(__MODULE__) == {:ok, :normal}
    Oban.drain_queue(queue: :default)
  end
end
