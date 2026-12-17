defmodule Conductor.Features.Conductor502Test do
  # dendral/conductor#502: Conductor reads the section `### Enforced Rules` of a Card and the marker
  # `(checked by review: ...)` of a guide, and still reads the old heading until conductor#500 removes it. The first two
  # scenarios drive the board reconcile on the test GitHost (test/support/adapters/git_host/fake.ex); the third gives
  # the guide text to `Checklist`, as the ReviewCode Command does after it reads the guides at master.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes.
  use Cabbage.Feature, async: false, file: "conductor-502.feature"

  import Conductor.BoardActions, only: [drag_into_build: 1]

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.Core.CodeReview.Checklist
  alias Conductor.Core.Lifecycle.Checks.SpecValid
  alias Conductor.FakeAISession
  alias Conductor.StateKeeperReads
  alias Conductor.Test.CardText

  @line "Each report names its Card: `test/report_test.exs`."

  @guide """
  # Reports

  ## Each Report Names Its Card

  A report names its Card in its first line.

  (checked by review: the review reads this section)

  ## Other Notes
  """

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    BoardActions.start_board()
  end

  defgiven ~r/^a Card with the section "### Enforced Rules" and no section "### Rules It Keeps"\z/,
           _,
           %{card: card} do
    text = CardText.valid(put: %{"Enforced Rules" => "- " <> @line})
    assert text =~ "### Enforced Rules\n- " <> @line
    refute text =~ "Rules It Keeps"
    Fake.write_card(card, text)
    :ok
  end

  # The old heading, the one form of it that this Card keeps until conductor#500.
  defgiven ~r/^a Card with the section "### Rules It Keeps"\z/, _, %{card: card} do
    text = String.replace(CardText.valid(), "### Enforced Rules", "### Rules It Keeps")
    refute text =~ "Enforced Rules"
    Fake.write_card(card, text)
    :ok
  end

  defwhen ~r/^Conductor walks the Card\z/, _, %{card: card} do
    drag_into_build(card)
  end

  defthen ~r/^SpecValid passes the Card, and the Engineer's first prompt lists each line of Enforced Rules\z/,
          _,
          %{card: card} do
    assert %{result: :pass} = StateKeeperReads.results(card)[SpecValid]
    assert [{^card, prompt}] = FakeAISession.first_prompts()
    assert prompt =~ "### Enforced Rules"
    assert prompt =~ "- [ ] " <> @line
  end

  defthen ~r/^SpecValid passes the Card\z/, _, %{card: card} do
    assert %{result: :pass} = StateKeeperReads.results(card)[SpecValid]
    assert FakeAISession.starts() == [card]
  end

  defgiven ~r/^a guide section that ends with "\(checked by review: the review reads this section\)"\z/,
           _,
           _ do
    {:ok, %{guides: [{"reports.md", @guide}]}}
  end

  defwhen ~r/^Conductor's code review builds its checklist\z/, _, %{guides: guides} do
    {:ok, %{items: Checklist.items(CardText.valid(), Checklist.rules(guides))}}
  end

  defthen ~r/^the checklist has that section as a RULE row\z/, _, %{items: items} do
    assert [%{key: "RULE reports.md#each-report-names-its-card", text: text}] =
             Enum.filter(items, &String.starts_with?(&1.key, "RULE "))

    assert text =~ "A report names its Card in its first line."
    refute text =~ "Other Notes"
  end
end
