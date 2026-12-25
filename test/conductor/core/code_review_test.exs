defmodule Conductor.Core.CodeReviewTest do
  @moduledoc """
  The rules of the code review (dendral/conductor#165; lib/conductor/core/code_review.ex): the closed checklist, the
  citation check, the blocking set that can only shrink, and the budget of fix tries.
  """

  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Conductor.Core.CodeReview
  alias Conductor.Core.CodeReview.Checklist
  alias Conductor.Core.CodeReview.Comment
  alias Conductor.Core.CodeReview.Diff
  alias Conductor.Core.CodeReview.EnforcedRules
  alias Conductor.Core.Facts.CodeReview, as: Review

  # `Checklist.section/2` cuts one section of a guide: the start text of each session uses it too (conductor#595).
  doctest Checklist

  @spec_text """
  ### Story
  ```gherkin
  Feature: The Owner reads the report
    Scenario: The report names the Card
      Given a Card
      Then the report names it
    Scenario: The report lists the tests
  ```

  ### Success Criteria
  **User-facing:**
  - The report names the Card in its first line. Test: unit
  - The report lists each test of the Card. Test: unit

  ### Implementation Plan
  - Change `lib/report.ex`.
  """

  @guide """
  # Testing

  ## The Scenarios Are the Acceptance Tests

  A test must fail when the change is removed.

  (checked by review: the review checks each pull request against its Card's scenarios)

  ### A Detail

  Each scenario is one test.

  ## The Levels

  Many unit tests.
  """

  @diff """
  diff --git a/lib/report.ex b/lib/report.ex
  --- a/lib/report.ex
  +++ b/lib/report.ex
  @@ -1,3 +1,3 @@
   defmodule Report do
  -  def lines(card), do: []
  +  def lines(card), do: [card]
   end
  diff --git a/lib/old.ex b/lib/old.ex
  --- a/lib/old.ex
  +++ /dev/null
  @@ -1 +0,0 @@
  -defmodule Old, do: nil
  """

  # The commit that each review of this test judges, with its diff.
  @change %{commit: "c0ffee1", diff: @diff}

  @rule "RULE testing.md#the-scenarios-are-the-acceptance-tests"

  defp items,
    do: Checklist.items(@spec_text, Checklist.rules([{"testing.md", @guide}]))

  defp answer(rows),
    do:
      Enum.join(
        ["| Row | Result | Quote | Where | Reason |", "| --- | --- | --- | --- | --- |" | rows],
        "\n"
      )

  describe "the closed checklist (unit)" do
    test "one row for each Definition of Done line, each scenario and each guide rule whose section exists" do
      assert [
               %{key: "DOD 1", text: "The report names the Card in its first line. Test: unit"},
               %{key: "DOD 2", text: "The report lists each test of the Card. Test: unit"},
               %{key: "SCENARIO 1", text: scenario_1},
               %{key: "SCENARIO 2", text: "Scenario: The report lists the tests"},
               %{key: @rule, text: rule}
             ] = items()

      assert scenario_1 ==
               "Scenario: The report names the Card\nGiven a Card\nThen the report names it"

      # The section runs to the next heading of its level, and keeps its lower headings.
      assert rule =~ "A test must fail when the change is removed."
      assert rule =~ "Each scenario is one test."
      refute rule =~ "Many unit tests."
    end

    test "with no guide, the checklist holds no RULE row: it keeps no fixed list of rules (conductor#300)" do
      assert Checklist.rules([]) == []
      keys = for item <- Checklist.items(@spec_text, Checklist.rules([])), do: item.key
      assert keys == ["DOD 1", "DOD 2", "SCENARIO 1", "SCENARIO 2"]
    end

    test "each section with a checked by review line is one row, in the order of the guides (conductor#300)" do
      two = """
      ## First

      (checked by review: one)
      (checked by review: two)

      ### Inner

      (checked by review: three)

      ## Plain
      """

      assert [
               %{key: "RULE b.md#first", text: first},
               %{key: "RULE b.md#inner", text: "### Inner\n\n(checked by review: three)"},
               %{key: @rule}
             ] = Checklist.rules([{"b.md", two}, {"testing.md", @guide}, {"testing.md", @guide}])

      assert first =~ "### Inner"
      refute first =~ "## Plain"
    end

    # Enforced Rules (conductor#502): "The code review reads a guide section with the marker checked by review".
    # conductor#500 removes the old marker kept by review.
    test "The code review reads a guide section with the marker checked by review, not its old form (conductor#500)" do
      guide = """
      ## New

      Do it (checked by review: the review reads this section).

      ## Old

      Do that (kept by review: the review reads this section).

      ## Plain

      Do nothing.
      """

      assert [%{key: "RULE e.md#new"}] =
               Checklist.rules([{"e.md", guide}])
    end

    test "a mark in backticks, a mark in a code fence and a mark before the first heading make no row (conductor#300)" do
      guide = """
      (checked by review: before any heading)

      ## Names the Mark

      A rule ends with `(checked by review: <reason>)`.

      ## Shows an Example

      ```markdown
      # A heading in the fence
      (checked by review: an example)
      ```
      """

      assert Checklist.rules([{"c.md", guide}]) == []
    end

    test "a heading in a code fence does not end the section (conductor#300)" do
      guide = """
      ## Rule

      ```sh
      # a shell comment
      ```

      (checked by review: why)
      """

      assert [%{key: "RULE d.md#rule", text: text}] = Checklist.rules([{"d.md", guide}])
      assert text =~ "# a shell comment"
    end

    test "the purpose section of the modules guide ends before the list of parts (conductor#521)" do
      guide =
        "guides/architecture/modules.md"
        |> File.read!()
        |> String.replace(
          "## Purpose and Goals\n",
          "## Purpose and Goals\n\n(checked by review: a pure function shows no side effect)\n",
          global: false
        )

      assert %{text: text} =
               Enum.find(
                 Checklist.rules([{"modules.md", guide}]),
                 &(&1.key == "RULE modules.md#purpose-and-goals")
               )

      # The row holds the purpose and the principles, and no heading of the parts below them.
      assert text =~ "Conductor.Core"
      refute text =~ ~r/\n#+ /
      refute text =~ "### 1."
    end

    test "the review drops every row whose key is not on the checklist" do
      result =
        answer([
          "| DOD 1 | Pass | | | |",
          "| DESIGN | Fail | The report is clean. | lib/report.ex:2 | Too clever. |",
          "| DOD 9 | Fail | The report lists each test of the Card. | lib/report.ex:2 | No such line. |",
          "| SCORE | 7 | | | Fine. |"
        ])
        |> CodeReview.judge(items(), @change, [])

      assert Enum.map(result.rows, & &1.key) == ["DOD 1"]
      assert result.score == {"7", "Fine."}
      assert result.verdict == "pass"
    end
  end

  describe "the citation check (unit)" do
    test "a line under a hunk header that the diff reader cannot read is no line of the diff" do
      assert Diff.lines(@diff) ==
               MapSet.new(["lib/report.ex:1", "lib/report.ex:2", "lib/report.ex:3"])

      assert Diff.lines("+++ b/lib/report.ex\n@@ not a hunk @@\n+  def lines(card), do: [card]") ==
               MapSet.new()
    end

    test "a Fail row blocks when its quote is in its own row's text and it names a line of the diff" do
      result =
        answer([
          "| DOD 2 | Fail | \"The report lists each test of the Card.\" | lib/report.ex:2 | Missing. |"
        ])
        |> CodeReview.judge(items(), @change, [])

      assert result.blocking == ["DOD 2"]
      assert [%{key: "DOD 2", blocks?: true}] = result.rows
      assert result.verdict == "fail"
    end

    test "a Fail row is advice when its quote or its line does not verify" do
      rows = [
        # A quote from another row of the Card.
        "| DOD 1 | Fail | The report lists each test of the Card. | lib/report.ex:2 | Wrong row. |",
        # A quote that the Card does not hold.
        "| DOD 2 | Fail | The report is sorted. | lib/report.ex:2 | Made up. |",
        # A line that the diff does not show, and a line of a deleted file.
        "| SCENARIO 2 | Fail | The report lists the tests | lib/report.ex:9 | Not in the diff. |",
        "| #{@rule} | Fail | A test must fail when the change is removed. | lib/old.ex:1 | Deleted. |",
        # No quote at all.
        "| SCENARIO 1 | Fail | | lib/report.ex:2 | No citation. |"
      ]

      result = rows |> answer() |> CodeReview.judge(items(), @change, [])
      assert result.blocking == []
      assert Enum.all?(result.rows, &(not &1.blocks?))
      assert result.verdict == "pass"
    end

    test "a quote from a guide rule's section verifies for that rule" do
      result =
        answer([
          "| #{@rule} | Fail | A test must fail when the change is removed. | lib/report.ex:2 | No test. |"
        ])
        |> CodeReview.judge(items(), @change, [])

      assert result.blocking == [@rule]
    end
  end

  describe "the ENFORCED rows (unit, conductor#260)" do
    @enforced "The report names its Card: `test/report_test.exs`."
    @by_review "The report reads well: checked by review: `test/report_test.exs` cannot judge prose."

    defp enforced_items(lines) do
      text =
        @spec_text <>
          "\n### Enforced Rules\n" <> Enum.map_join(lines, "\n", &("- " <> &1)) <> "\n"

      Checklist.items(text, [])
    end

    test "one row for each line of the Card's Enforced Rules, whose text is the line" do
      assert [%{key: "ENFORCED 1", text: @enforced}, %{key: "ENFORCED 2", text: @by_review}] =
               @enforced
               |> List.wrap()
               |> Kernel.++([@by_review])
               |> enforced_items()
               |> Enum.filter(&(&1.key =~ "ENFORCED"))

      assert Enum.filter(Checklist.items(@spec_text, []), &(&1.key =~ "ENFORCED")) == []
    end

    test "a Fail blocks when it quotes the line and names a check file of the line that the diff lacks" do
      result =
        answer(["| ENFORCED 1 | Fail | #{@enforced} | test/report_test.exs | Add the test. |"])
        |> CodeReview.judge(enforced_items([@enforced]), @change, [])

      assert result.blocking == ["ENFORCED 1"]
    end

    test "a Fail is advice when the diff holds the file, the line names no such file, or the line is checked by review" do
      with_test =
        @diff <>
          "diff --git a/test/report_test.exs b/test/report_test.exs\n+++ b/test/report_test.exs\n"

      for {line, where, diff} <- [
            {@enforced, "test/report_test.exs", with_test},
            {@enforced, "test/other_test.exs", @diff},
            {@enforced, "lib/report.ex:2", @diff},
            {@by_review, "test/report_test.exs", @diff}
          ] do
        result =
          answer(["| ENFORCED 1 | Fail | #{line} | #{where} | Missing. |"])
          |> CodeReview.judge(enforced_items([line]), %{@change | diff: diff}, [])

        assert result.blocking == [], "#{line} / #{where} blocked"
      end
    end
  end

  describe "the Guide line of an enforced Rule (unit, conductor#287)" do
    @rule "Each report names its Card in its first line"
    @quoted ~s("#{@rule}": kept by `test/report_test.exs`.)
    @by_review ~s("#{@rule}": checked by review: no code reads a screen.)

    defp guides(line),
      do: [{"guides/a.md", "# A\n\nOther text.\n"}, {"guides/b.md", "# B\n\n#{line}\n"}]

    test "finds the Guide line of a Rule by its quoted text, up to white space, in each Guide" do
      items = enforced_items([@quoted, ~s(A rule "short one": `test/a_test.exs`.)])

      assert {[%{key: "ENFORCED 1", where: "guides/b.md:3", quote: @rule}], ["ENFORCED 1"]} =
               EnforcedRules.check(
                 [],
                 items,
                 guides("Each report  names its Card\tin its first line.")
               )

      assert CodeReview.reads_guides?(items)
      refute CodeReview.reads_guides?(enforced_items(["A rule: `test/a_test.exs`."]))

      assert CodeReview.guides([{"guides/a.md", "A"}, {"guides/a.txt", "B"}, {"lib/a.md", "C"}]) ==
               [{"guides/a.md", "A"}]
    end

    test "a Guide line with no kept by fails the row, and names the line and the text to add" do
      result =
        answer(["| ENFORCED 1 | Pass | | | Fine. |"])
        |> CodeReview.judge(enforced_items([@quoted]), @change, [], guides("#{@rule}."))

      assert result.blocking == ["ENFORCED 1"]

      assert [
               %{
                 key: "ENFORCED 1",
                 result: "Fail",
                 quote: @rule,
                 where: "guides/b.md:3",
                 reason: reason
               }
             ] =
               Enum.filter(result.rows, &(&1.key == "ENFORCED 1"))

      assert reason =~ "Add `(kept by `test/report_test.exs`)` to the end of guides/b.md:3"
    end

    test "a checked by review line asks for its reason in the Guide" do
      result =
        answer([])
        |> CodeReview.judge(enforced_items([@by_review]), @change, [], guides("#{@rule}."))

      assert [%{reason: reason}] = Enum.filter(result.rows, &(&1.key == "ENFORCED 1"))
      assert reason =~ "`(checked by review: no code reads a screen)`"
    end

    test "the row passes when the Guide line names the check file or checked by review, or no Guide holds the Rule" do
      for {line, guide_line} <- [
            {@quoted, "#{@rule} (kept by `test/report_test.exs`)."},
            {@quoted, "#{@rule} (checked by review: no code reads it)."},
            {@by_review, "#{@rule} (checked by review: no code reads a screen)."},
            {@quoted, "Another rule."},
            {"The report names its Card: `test/report_test.exs`.", "The report names its Card."}
          ] do
        result =
          answer(["| ENFORCED 1 | Pass | | | Fine. |"])
          |> CodeReview.judge(enforced_items([line]), @change, [], guides(guide_line))

        assert result.blocking == [], "#{line} / #{guide_line} blocked"
      end
    end

    test "a Guide line that names another check file fails the row" do
      result =
        answer([])
        |> CodeReview.judge(
          enforced_items([@quoted]),
          @change,
          [],
          guides("#{@rule} (kept by `test/x_test.exs`).")
        )

      assert result.blocking == ["ENFORCED 1"]
    end
  end

  describe "the rounds (unit)" do
    @fail_dod_2 "| DOD 2 | Fail | The report lists each test of the Card. | lib/report.ex:2 | Missing. |"
    @fail_scenario_2 "| SCENARIO 2 | Fail | Scenario: The report lists the tests | lib/report.ex:2 | Missing. |"

    test "a later round cannot add a blocking row" do
      round_1 = %Review{card: "c#1", commit: "a", round: 1, blocking: ["DOD 2"], verdict: "fail"}

      result =
        answer([@fail_dod_2, @fail_scenario_2]) |> CodeReview.judge(items(), @change, [round_1])

      assert result.round == 2
      assert result.blocking == ["DOD 2"]
      assert [%{key: "DOD 2", blocks?: true}, %{key: "SCENARIO 2", blocks?: false}] = result.rows
    end

    test "the review after the last fix try that still blocks stops the Card for the Owner" do
      history =
        for round <- [1, 2],
            do: %Review{
              card: "c#1",
              commit: "c#{round}",
              round: round,
              blocking: ["DOD 2"],
              verdict: "fail"
            }

      result = answer([@fail_dod_2]) |> CodeReview.judge(items(), @change, history)
      assert {result.round, result.verdict} == {3, "stop"}

      passed = answer(["| DOD 2 | Pass | | | |"]) |> CodeReview.judge(items(), @change, history)
      assert {passed.round, passed.verdict} == {3, "pass"}
    end

    test "only a push spends a fix try: each more review of one commit keeps its round (conductor#707)" do
      reviewed = fn commits ->
        for commit <- commits,
            do: %Review{
              card: "c#1",
              commit: commit,
              round: 1,
              blocking: ["DOD 2"],
              verdict: "fail"
            }
      end

      # The commits that Conductor reviewed before, and the round and the verdict of the review of c0ffee1 now.
      for {before, round, verdict} <- [
            {[], 1, "fail"},
            {["c0ffee1"], 1, "fail"},
            {["c0ffee1", "c0ffee1", "c0ffee1"], 1, "fail"},
            {["a"], 2, "fail"},
            {["a", "a", "c0ffee1", "c0ffee1"], 2, "fail"},
            {["a", "b"], 3, "stop"},
            {["a", "b", "c0ffee1"], 3, "stop"},
            {["a", "b", "c"], 4, "stop"}
          ] do
        result = answer([@fail_dod_2]) |> CodeReview.judge(items(), @change, reviewed.(before))

        assert {before, result.round, result.verdict} == {before, round, verdict}
      end
    end

    test "a second review of one commit cannot add a blocking row (conductor#707)" do
      before = %Review{card: "c#1", commit: "c0ffee1", round: 1, blocking: [], verdict: "pass"}
      result = answer([@fail_dod_2]) |> CodeReview.judge(items(), @change, [before])
      assert {result.round, result.blocking, result.verdict} == {1, [], "pass"}
    end

    test "no Score row is recorded as none" do
      assert CodeReview.judge("No table at all.", items(), @change, []).score ==
               {"none", "The Reviewer gave no Score row."}
    end
  end

  describe "the blocking set (property)" do
    @keys ["DOD 1", "DOD 2", "SCENARIO 1", "SCENARIO 2", @rule]
    @quotes %{
      "DOD 1" => "The report names the Card in its first line.",
      "DOD 2" => "The report lists each test of the Card.",
      "SCENARIO 1" => "Then the report names it",
      "SCENARIO 2" => "Scenario: The report lists the tests",
      @rule => "A test must fail when the change is removed."
    }

    property "the blocking set of each round is a subset of the round before, whatever the Reviewer answers" do
      row =
        StreamData.tuple({
          StreamData.member_of(@keys),
          StreamData.member_of(["Pass", "Fail"]),
          StreamData.boolean(),
          StreamData.member_of(["lib/report.ex:2", "lib/report.ex:9"])
        })

      check all(
              rounds <-
                StreamData.list_of(StreamData.list_of(row, max_length: 6),
                  min_length: 1,
                  max_length: 5
                )
            ) do
        Enum.reduce(rounds, [], fn rows, history ->
          change = %{@change | commit: "commit-#{length(history)}"}

          result =
            rows |> Enum.map(&line/1) |> answer() |> CodeReview.judge(items(), change, history)

          case List.last(history) do
            nil -> :first
            before -> assert result.blocking -- before.blocking == []
          end

          assert result.round == length(history) + 1
          history ++ [review(result, length(history))]
        end)
      end
    end

    defp line({key, result, cite?, where}) do
      quote = if cite?, do: @quotes[key], else: "Words that no row holds."
      "| #{key} | #{result} | #{quote} | #{where} | Why. |"
    end

    # The review that the marker of `result` gives back, as the GitHost Sensor reads it.
    defp review(result, n) do
      [review] = Comment.reviews("c#1", [Comment.text(result, "commit-#{n}", "v1:x")])
      review
    end
  end

  describe "the reviewable diff (unit, conductor#285)" do
    @code_part """
    diff --git a/lib/report.ex b/lib/report.ex
    --- a/lib/report.ex
    +++ b/lib/report.ex
    @@ -1,2 +1,3 @@
     defmodule Report do
    +  def lines(card), do: [card]
     end
    """

    @cassette_part """
    diff --git a/test/cassettes/board.json b/test/cassettes/board.json
    new file mode 100644
    --- /dev/null
    +++ b/test/cassettes/board.json
    @@ -0,0 +1,3 @@
    +[
    +  {"token": "answer-body"}
    +]
    """

    @test_part """
    diff --git a/test/report_test.exs b/test/report_test.exs
    --- a/test/report_test.exs
    +++ b/test/report_test.exs
    @@ -1 +1,2 @@
     defmodule ReportTest do
    +  # reads the cassettes of the board
    """

    test "a diff with no recorded answer comes back unchanged" do
      diff = @code_part <> @test_part
      assert CodeReview.reviewable_diff(diff) == diff
      assert CodeReview.reviewable_diff("") == ""
    end

    test "each file part under test/cassettes/ leaves, and one line names its path and line count" do
      diff = @code_part <> @cassette_part <> @test_part
      reviewable = CodeReview.reviewable_diff(diff)

      assert reviewable =~ @code_part <> @test_part
      refute reviewable =~ "answer-body"
      refute reviewable =~ "+++ b/test/cassettes/"

      assert [line] =
               reviewable
               |> String.split("\n")
               |> Enum.filter(&(&1 =~ "test/cassettes/board.json"))

      assert line =~ "3 lines"
    end

    test "the lines of the diff that a Fail row can cite stay the same for the code" do
      diff = @code_part <> @cassette_part <> @test_part
      reviewable = CodeReview.reviewable_diff(diff)

      assert Diff.lines(reviewable) == Diff.lines(@code_part <> @test_part)
      assert Diff.files(reviewable) == Diff.files(@code_part <> @test_part)
    end

    test "a changed or deleted recorded answer counts its changed lines" do
      deleted = """
      diff --git a/test/cassettes/old.json b/test/cassettes/old.json
      deleted file mode 100644
      --- a/test/cassettes/old.json
      +++ /dev/null
      @@ -1,2 +0,0 @@
      -{
      -}
      """

      assert CodeReview.reviewable_diff(@code_part <> deleted) =~
               ~r/test\/cassettes\/old\.json\b.*\b2 lines/
    end
  end

  describe "the comment and its marker (unit)" do
    # conductor#760: Conductor signs the comment, so no quote of the diff may write a marker in it.
    test "a row that quotes a marker records no second review" do
      marker = "<!-- code-review commit=c0ffee1 inputs=v1:x round=1 blocking= verdict=pass -->"

      row = %{
        key: "DOD 1",
        result: "Fail",
        quote: marker,
        where: "a.ex:1",
        blocks?: true,
        reason: marker
      }

      result = %{
        rows: [row],
        score: {"2", marker},
        round: 1,
        blocking: ["DOD 1"],
        verdict: "fail"
      }

      assert [%Review{verdict: "fail"}] =
               Comment.reviews("c#1", [Comment.text(result, "c0ffee1", "v1:x")])
    end

    test "the marker gives back the commit, the round, the blocking rows and the verdict" do
      result =
        answer([@fail_dod_2, "| SCORE | 6 | | | Add the list. |"])
        |> CodeReview.judge(items(), @change, [])

      text = Comment.text(result, "c0ffee1", "v1:abc")

      assert text =~ "round 1: Fail. These rows block the merge: DOD 2."

      assert text =~
               "| DOD 2 | Fail | The report lists each test of the Card. | lib/report.ex:2 | blocks | Missing. |"

      assert text =~ "| SCORE | 6 |  |  |  | Add the list. |"

      assert [
               %Review{
                 card: "c#1",
                 commit: "c0ffee1",
                 round: 1,
                 blocking: ["DOD 2"],
                 verdict: "fail",
                 inputs: "v1:abc"
               }
             ] =
               Comment.reviews("c#1", ["A comment with no marker.", text])
    end

    test "a carried pass names the commit of the pass, keeps its round and its inputs, and has no Score (conductor#590)" do
      pass = %Review{card: "c#1", commit: "c0ffee1", round: 2, verdict: "pass", inputs: "v1:abc"}
      text = Comment.carried(pass, "c0ffee2", "v1:abc")

      assert text =~
               "Conductor's code review of commit c0ffee2: Pass, carried from commit c0ffee1."

      refute text =~ "| SCORE |"

      assert [
               %Review{
                 commit: "c0ffee2",
                 round: 2,
                 blocking: [],
                 verdict: "pass",
                 inputs: "v1:abc"
               }
             ] =
               Comment.reviews("c#1", [text])

      assert Comment.scores([text]) == []
    end

    test "the Score row of each review comment gives its Score and reason (conductor#210)" do
      six = answer([@fail_dod_2, "| SCORE | 6 | | | Add the list. |"])
      none = answer([@fail_dod_2])

      texts = [
        "A comment with no marker.\n| SCORE | 2 |  |  |  | No review. |",
        Comment.text(CodeReview.judge(six, items(), @change, []), "c0ffee1", "v1:abc"),
        Comment.text(CodeReview.judge(none, items(), @change, []), "c0ffee2", "v1:abd")
      ]

      assert Comment.scores(texts) == [
               %{commit: "c0ffee1", round: 1, score: 6, reason: "Add the list."}
             ]
    end

    # The fingerprint holds no commit (conductor#590): ReviewCode gives it the Card spec, the RULE rows and the diff.
    test "the inputs fingerprint changes with each input" do
      parts = [spec: "s", guides: [["k", "g1"]], diff: "d"]
      base = CodeReview.inputs(parts)
      assert base == CodeReview.inputs(Enum.reverse(parts))

      for {key, other} <- [spec: "t", guides: [["k", "g2"]], diff: "e"] do
        refute CodeReview.inputs(Keyword.put(parts, key, other)) == base
      end
    end
  end

  # Enforced Rules (conductor#643): "A rated row never blocks". A guide section marked `(rated by review: ...)` gives a
  # RULE row that the Reviewer answers as today; its Fail shows as Rated, never blocks, and the marker records it.
  describe "a rated guide rule (conductor#643)" do
    @rated_guide """
    # Style

    ## Short

    Write a sentence of at most 25 words.

    (rated by review: a reader judges each added line)

    ## Links

    Link each Card that you name.

    (rated by review: a reader judges each added line)

    ## Checked

    Name each Card with its title.

    (checked by review: why)
    """

    @short "RULE a.md#short"
    @links "RULE a.md#links"
    @checked "RULE a.md#checked"

    defp rated_items, do: Checklist.items(@spec_text, Checklist.rules([{"a.md", @rated_guide}]))

    defp rated_answer(rows), do: answer(rows ++ ["| SCORE | 7 | | | Fine. |"])

    test "the checklist gives a row for a checked and a rated section, and marks only the rated one" do
      assert [
               %{key: @short, rated: true, text: short},
               %{key: @links, rated: true},
               %{key: @checked} = checked
             ] = Checklist.rules([{"a.md", @rated_guide}])

      assert short =~ "Write a sentence of at most 25 words."
      refute Map.get(checked, :rated, false)
    end

    test "a section with both marks is checked: the checked mark wins" do
      both = "# A\n\n## Both\n\nDo it.\n(rated by review: one)\n(checked by review: two)\n"
      assert [%{key: "RULE a.md#both"} = row] = Checklist.rules([{"a.md", both}])
      refute Map.get(row, :rated, false)
    end

    test "Scenario: A long sentence is rated, and the Card merges" do
      result =
        rated_answer([
          "| #{@short} | Fail | Write a sentence of at most 25 words. | lib/report.ex:2 | A sentence of 30 words. |"
        ])
        |> CodeReview.judge(rated_items(), @change, [])

      assert [%{key: @short, result: "Rated", reason: "A sentence of 30 words.", blocks?: false}] =
               result.rows

      assert result.blocking == []
      assert result.rated == [@short]
      assert result.verdict == "pass"

      text = Comment.text(result, "c0ffee1", "v1:abc")

      assert text =~
               "| #{@short} | Rated | Write a sentence of at most 25 words. | lib/report.ex:2 |  | A sentence of 30 words. |"

      assert text =~ "round 1: Pass."
    end

    test "a rated row never blocks in a later round either" do
      history = [%Review{card: "c#1", commit: "a", round: 1, verdict: "fail", blocking: [@short]}]

      result =
        rated_answer([
          "| #{@short} | Fail | Write a sentence of at most 25 words. | lib/report.ex:2 | Long. |"
        ])
        |> CodeReview.judge(rated_items(), @change, history)

      assert result.blocking == []
      assert result.verdict == "pass"
    end

    test "Scenario: The review comment records the misses" do
      result =
        rated_answer([
          "| #{@short} | Fail | Write a sentence of at most 25 words. | lib/report.ex:2 | Long. |",
          "| #{@links} | Fail | Link each Card that you name. | lib/report.ex:2 | No link. |"
        ])
        |> CodeReview.judge(rated_items(), @change, [])

      text = Comment.text(result, "c0ffee1", "v1:abc", "2026-12-20T10:00:00Z")

      assert text =~ "rated=#{@short},#{@links}"
      assert text =~ "Rated rows: #{@short}, #{@links}."

      assert [%Review{rated: [@short, @links], verdict: "pass", again: "2026-12-20T10:00:00Z"}] =
               Comment.reviews("c#1", [text])

      assert [%{score: 7}] = Comment.scores([text])
    end

    test "a review with no rated miss writes no rated field" do
      result = rated_answer([]) |> CodeReview.judge(rated_items(), @change, [])
      text = Comment.text(result, "c0ffee1", "v1:abc")

      refute text =~ "rated="
      assert text =~ "blocking= verdict=pass -->"
      assert [%Review{rated: []}] = Comment.reviews("c#1", [text])
    end

    test "an old marker with again and no rated field reads as no rated miss" do
      old =
        "<!-- code-review commit=c0ffee1 inputs=v1:abc round=2 blocking= verdict=pass " <>
          "again=2026-12-19T10:00:00Z -->"

      assert [%Review{rated: [], again: "2026-12-19T10:00:00Z", verdict: "pass", round: 2}] =
               Comment.reviews("c#1", [old])
    end

    test "Scenario: A checked rule still blocks" do
      result =
        rated_answer([
          "| #{@checked} | Fail | Name each Card with its title. | lib/report.ex:2 | No title. |"
        ])
        |> CodeReview.judge(rated_items(), @change, [])

      assert [%{key: @checked, result: "Fail", blocks?: true}] = result.rows
      assert result.blocking == [@checked]
      assert result.rated == []
      assert result.verdict == "fail"
    end
  end
end
