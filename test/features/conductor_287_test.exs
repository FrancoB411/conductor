defmodule Conductor.Features.Conductor287Test do
  # dendral/conductor#287: a Rule that a Card adds to a Guide names the Check that keeps it on the same line, and the
  # `ENFORCED` row of the code review checks that line by code. The steps drive the real Gitea Adapter through the Gitea
  # twin (test/support/adapters/git_host/gitea/twin.ex); the test Reviewer (test/support/fake_reviewer.ex) gives the
  # saved answer, as the AI Coding Tool would. The Reviewer passes the row in both scenarios: only the code check fails
  # it.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config, and the StateKeeper is a
  # named process.
  use Cabbage.Feature, async: false, file: "conductor-287.feature"

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.FakeAISession
  alias Conductor.FakeReviewer
  alias Conductor.Inputs.Sensors
  alias Conductor.Test.CardText

  @check "test/report_test.exs"
  @rule "Each report names its Card in its first line"
  @line ~s("#{@rule}": kept by `#{@check}`.)
  @guide "guides/architecture/reports.md"

  # The diff of the pull request: the check file, and the Rule in the Guide at line 3.
  @diff """
  diff --git a/test/report_test.exs b/test/report_test.exs
  --- /dev/null
  +++ b/test/report_test.exs
  @@ -0,0 +1,2 @@
  +defmodule ReportTest do
  +end
  diff --git a/guides/architecture/reports.md b/guides/architecture/reports.md
  --- a/guides/architecture/reports.md
  +++ b/guides/architecture/reports.md
  @@ -1,2 +1,3 @@
   # Reports

  +RULE_LINE
  """

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    start_supervised!(FakeAISession)
    start_supervised!(FakeReviewer)
    :ok
  end

  # The pull request comes in the next step, which needs the Card.
  defgiven ~r/^a Card whose Enforced Rules line names a Rule and its check file\z/, _, _ do
    :ok
  end

  defgiven ~r/^a pull request that adds the check file and the Rule to a Guide with "kept by" and that file\z/,
           _,
           _ do
    {:ok, %{card: green_card("#{@rule} (kept by `#{@check}`).")}}
  end

  defgiven ~r/^a pull request that adds the check file and the Rule to a Guide with no "kept by"\z/,
           _,
           _ do
    {:ok, %{card: green_card("#{@rule}.")}}
  end

  defwhen ~r/^Conductor reviews it\z/, _, %{card: card} do
    for _n <- 1..3, do: tick(card)
    :ok
  end

  defthen ~r/^the ENFORCED row of that line passes\z/, _, %{card: card} do
    assert [review] = reviews(card)
    assert review =~ "round=1 blocking= verdict=pass"
    assert [["ENFORCED 1", "Pass" | _rest]] = enforced_rows(review)
  end

  defthen ~r/^the ENFORCED row of that line fails\z/, _, %{card: card} do
    assert [review] = reviews(card)
    assert review =~ "round=1 blocking=ENFORCED 1 verdict=fail"
    assert [["ENFORCED 1", "Fail", @rule, _where, "blocks", _reason]] = enforced_rows(review)
  end

  defthen ~r/^it names the Guide, the line and the text "kept by" with the check file\z/,
          _,
          %{card: card} do
    assert [review] = reviews(card)
    assert [[_key, _result, _quote, where, _blocks, reason]] = enforced_rows(review)
    assert where == "#{@guide}:3"
    assert reason =~ "#{@guide}:3"
    assert reason =~ "(kept by `#{@check}`)"
  end

  # A reversible Card whose Enforced Rules holds @line, moved into Build by the Owner, whose pull request at c0ffee1
  # adds the check file and `rule_line` to the Guide at line 3, and passed CI. The Reviewer passes every row.
  defp green_card(rule_line) do
    card = Twin.add_card("keeps-#{System.unique_integer([:positive])}")
    [repo, _number] = String.split(card, "#")
    Twin.write_card(card, CardText.valid(put: %{"Enforced Rules" => "- " <> @line}))
    Twin.move(card, "Build")
    tick(card)

    Twin.commit_tree(repo, "c0ffee1", %{
      @check => "defmodule ReportTest do\nend\n",
      @guide => "# Reports\n\n#{rule_line}\n",
      "lib/report.ex" => "defmodule Report do\nend\n"
    })

    Twin.open_pull_request(card, "c0ffee1", [@check, @guide])
    Twin.diff(card, String.replace(@diff, "RULE_LINE", rule_line))
    Twin.ci(card, "success")

    FakeReviewer.answer(card, """
    | Row | Result | Quote | Where | Reason |
    | --- | --- | --- | --- | --- |
    | ENFORCED 1 | Pass | | | The check file is in the diff. |
    | SCORE | 9 | | | Fine. |
    """)

    card
  end

  defp reviews(card), do: Enum.filter(Twin.comments(card), &(&1 =~ "<!-- code-review "))

  defp enforced_rows(review) do
    for [cells] <- Regex.scan(~r/^\| (ENFORCED .*) \|$/m, review, capture: :all_but_first),
        do: String.split(cells, " | ")
  end

  defp tick(card) do
    :ok = BoardActions.read_column(card)
    :ok = Sensors.GitHost.read(card)
    Oban.drain_queue(queue: :default)
  end
end
