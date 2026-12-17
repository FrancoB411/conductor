defmodule Conductor.Features.Conductor260Test do
  # dendral/conductor#260: the Engineer gets each check that its Card names as a task, and the exact fix when one is
  # missing. The steps drive the real Gitea Adapter through the Gitea twin (test/support/adapters/git_host/gitea/twin.ex);
  # the test Reviewer (test/support/fake_reviewer.ex) gives the saved answer, as the AI Coding Tool would.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config, and the StateKeeper is a
  # named process.
  use Cabbage.Feature, async: false, file: "conductor-260.feature"

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.FakeAISession
  alias Conductor.FakeReviewer
  alias Conductor.GuideChecks
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.Sensors
  alias Conductor.StateKeeperReads
  alias Conductor.Test.CardText

  @check "test/report_test.exs"
  @line "Each report names its Card: `#{@check}`."
  @by_review "The report reads well: checked by review: no code can judge prose."

  # The diff of the pull request: lib/report.ex only, with no test file.
  @diff """
  diff --git a/lib/report.ex b/lib/report.ex
  --- a/lib/report.ex
  +++ b/lib/report.ex
  @@ -1,2 +1,3 @@
   defmodule Report do
  +  def lines(card), do: [card]
   end
  """

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    start_supervised!(FakeAISession)
    start_supervised!(FakeReviewer)
    :ok
  end

  # Scenario: The Engineer gets the checks at the start

  defgiven ~r/^a Card whose Enforced Rules section names a test file\z/, _, _ do
    card = Twin.add_card("keeps-#{System.unique_integer([:positive])}")
    Twin.write_card(card, text(@line))
    {:ok, %{card: card}}
  end

  defwhen ~r/^Conductor starts the Engineer\z/, _, %{card: card} do
    Twin.move(card, "Build")
    tick(card)
    :ok
  end

  defthen ~r/^the first prompt lists that test file as a task\z/, _, %{card: card} do
    assert [{^card, prompt}] = FakeAISession.first_prompts()
    assert prompt =~ "read AGENTS.md"
    assert prompt =~ "- [ ] " <> @line
  end

  # Scenario: A named check is missing from the pull request

  # The Card and its pull request come in the next step, which writes @line into the Card.
  defgiven ~r/^a Card that names a test file in Enforced Rules\z/, _, _ do
    :ok
  end

  defgiven ~r/^a pull request with no such file\z/, _, _ do
    line = @line
    card = green_card(line)

    FakeReviewer.answer(card, """
    | Row | Result | Quote | Where | Reason |
    | --- | --- | --- | --- | --- |
    | ENFORCED 1 | Fail | #{line} | #{@check} | Add the test that the Card names. |
    | SCORE | 6 | | | The named check is missing. |
    """)

    {:ok, %{card: card}}
  end

  defwhen ~r/^Conductor reviews the pull request\z/, _, %{card: card} do
    ticks(card, 3)
    :ok
  end

  defthen ~r/^the review row fails, quotes the Card's line and names the file\z/, _, %{card: card} do
    assert [review] = reviews(card)
    assert review =~ "round=1 blocking=ENFORCED 1 verdict=fail"
    assert [["ENFORCED 1", "Fail", quote, @check, "blocks" | _rest]] = enforced_rows(review)
    assert quote == @line
  end

  defthen ~r/^the Engineer gets a Fresh Start with the review comment\z/, _, %{card: card} do
    assert StateKeeperReads.stage(card) == :build
    assert [{^card, prompt}] = FakeAISession.fresh_start_prompts()
    assert prompt =~ "code-review comment of commit c0ffee1"
    assert prompt =~ "- [ ] " <> @line
  end

  # Scenario: A guide names a check file that does not exist

  defgiven ~r/^a pull request that changes a guide line to name a check file that does not exist\z/,
           _,
           _ do
    dir = Path.join(System.tmp_dir!(), "guides-#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    on_exit(fn -> File.rm_rf!(dir) end)
    guide = Path.join(dir, "guide.md")

    File.write!(guide, """
    # A guide

    A test keeps the rule (`test/architecture/no_such_check_test.exs`).
    """)

    {:ok, %{guide: guide}}
  end

  defwhen ~r/^CI runs\z/, _, %{guide: guide} do
    {:ok, %{gaps: GuideChecks.gaps([guide])}}
  end

  defthen ~r/^the test fails and names the guide, the line, the file and the two ways out\z/,
          _,
          %{guide: guide, gaps: gaps} do
    assert [gap] = gaps
    assert gap =~ "#{guide}:3"
    assert gap =~ "`test/architecture/no_such_check_test.exs`"
    assert gap =~ "add the check"
    assert gap =~ "`checked by review:`"
  end

  # Scenario: Checked by review is a valid answer

  defgiven ~r/^a Card line "checked by review:" with a reason\z/, _, _ do
    card = green_card(@by_review)

    # The Reviewer reads the reason as the answer. A Fail on that line would block nothing either
    # (test/conductor/core/code_review_test.exs): the line names no check file to add.
    FakeReviewer.answer(card, """
    | Row | Result | Quote | Where | Reason |
    | --- | --- | --- | --- | --- |
    | ENFORCED 1 | Pass | | | Checked by review, with a reason. |
    | SCORE | 9 | | | Fine. |
    """)

    {:ok, %{card: card}}
  end

  defthen ~r/^the row passes\z/, _, %{card: card} do
    assert [review] = reviews(card)
    assert review =~ "round=1 blocking= verdict=pass"
    assert [["ENFORCED 1", "Pass" | _rest]] = enforced_rows(review)
    assert %{merged: true} = Twin.pull_request(card)
  end

  defp text(line), do: CardText.valid(put: %{"Enforced Rules" => "- " <> line})

  # A reversible Card whose Enforced Rules holds `line`, moved into Build by the Owner, whose pull request at c0ffee1
  # holds @diff and passed CI.
  defp green_card(line) do
    card = Twin.add_card("keeps-#{System.unique_integer([:positive])}")
    Twin.write_card(card, text(line))
    Twin.move(card, "Build")
    tick(card)
    # The Engineer ends its turn, so a Fresh Start types at once (conductor#274).
    HookPass.send(card, "Stop", DateTime.utc_now(), %{})
    Twin.open_pull_request(card, "c0ffee1", ["lib/report.ex"])
    Twin.diff(card, @diff)
    Twin.ci(card, "success")
    card
  end

  defp reviews(card), do: Enum.filter(Twin.comments(card), &(&1 =~ "<!-- code-review "))

  defp enforced_rows(review) do
    for [cells] <- Regex.scan(~r/^\| (ENFORCED .*) \|$/m, review, capture: :all_but_first),
        do: String.split(cells, " | ")
  end

  defp ticks(card, n), do: for(_n <- 1..n, do: tick(card))

  defp tick(card) do
    :ok = BoardActions.read_column(card)
    :ok = Sensors.GitHost.read(card)
    Oban.drain_queue(queue: :default)
  end
end
