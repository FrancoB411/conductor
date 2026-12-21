defmodule Conductor.Features.Conductor677Test do
  # dendral/conductor#677: the Engineer writes the Read-back of its Card before any code. That edit is its own write,
  # so it is no Input: `Conductor.Core.Notices` leaves the Read-back section out when it names the changed sections.
  # A change of other sections still reaches the Engineer, and names those sections only.
  # The steps run as the tests of conductor#57 do: the board reconcile on the test GitHost
  # (test/support/adapters/git_host/fake.ex) and the test Engineer (test/support/fake_ai_session.ex), then each Command
  # that it picked.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes, and ObanUniqueJob writes to
  # the shared sandbox.
  use Cabbage.Feature, async: false, file: "conductor-677.feature"

  import Conductor.BoardActions, only: [drag_into_build: 1, reconcile: 0]
  import Ecto.Query, only: [from: 2]

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.FakeAISession
  alias Conductor.Inputs.HookPass
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.Test.CardText

  @story """
  Feature: A test Card
    As the Owner
    So that a test has a Card to build
    I want a Card that passes the rules

    Scenario: The Card builds
      Given a Card in Build
      When its Engineer works
      Then its pull request opens and its CI passes
  """

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    BoardActions.start_board()
  end

  # Scenario: The Engineer writes its Read-back

  defgiven ~r/^a Card in Build whose Read-back is empty\z/, _, %{card: card} do
    in_build(card, text(""))
  end

  defwhen ~r/^the Engineer writes the Read-back section\z/, _, %{card: card} do
    edit(card, text("- **Goal:** the Engineer hears of no edit of its own Read-back."))
  end

  defthen ~r/^Conductor sends no notify_engineer\z/, _, %{card: card} do
    assert notify_engineer_jobs(card) == []
    assert FakeAISession.notices() == []
    :ok
  end

  # Scenario: The TechLead changes another section

  defgiven ~r/^a Card in Build with a Read-back\z/, _, %{card: card} do
    in_build(card, text("- **Goal:** one."))
  end

  defwhen ~r/^the TechLead changes the Implementation Plan and the Read-back\z/, _, %{card: card} do
    edit(
      card,
      text("- **Goal:** two.", %{"Implementation Plan" => "- `lib/conductor/core/notices.ex`"})
    )
  end

  defthen ~r/^Conductor tells the Engineer of a card_changed Input that names the Implementation Plan only\z/,
          _,
          %{card: card} do
    assert [{^card, notice}] = FakeAISession.notices()
    assert notice =~ "Card #{card} changed: Implementation Plan. Read the Card again"
    refute notice =~ "Read-back"
    :ok
  end

  # Scenario: The TechLead changes the Story

  defgiven ~r/^a Card in Build\z/, _, %{card: card} do
    in_build(card, CardText.valid())
  end

  defwhen ~r/^the TechLead changes the Story\z/, _, %{card: card} do
    edit(card, CardText.valid(story: @story))
  end

  defthen ~r/^Conductor tells the Engineer of a card_changed Input that names the Story\z/, _, %{
    card: card
  } do
    assert [{^card, notice}] = FakeAISession.notices()
    assert notice =~ "Card #{card} changed: Story. Read the Card again"
    :ok
  end

  # A Card text that passes the rules, with `read_back` under its Read-back heading, and `put` as in `CardText.valid/1`.
  defp text(read_back, put \\ %{}),
    do: CardText.valid(put: put) <> "### Read-back\n" <> read_back <> "\n"

  # The Owner's drag puts the Card with the text `body` in Build, and its Engineer runs between turns: a notice types
  # at once.
  defp in_build(card, body) do
    Fake.write_card(card, body)
    drag_into_build(card)
    HookPass.send(card, "Stop", DateTime.utc_now(), %{})
    reconcile()
    assert FakeAISession.starts() == [card]
    assert FakeAISession.notices() == []
    :ok
  end

  defp edit(card, body) do
    Fake.write_card(card, body)
    reconcile()
    :ok
  end

  # Each notify_engineer Command that ObanUniqueJob holds for `card`.
  defp notify_engineer_jobs(card) do
    for %{"card" => ^card, "command" => "notify_engineer"} = args <-
          Repo.all(from(job in Oban.Job, select: job.args)),
        do: args
  end
end
