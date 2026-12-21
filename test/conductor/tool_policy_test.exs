defmodule Conductor.ToolPolicyTest do
  # conductor#650: an Engineer asks with a comment, never with a dialog. The deny rule `ask_with_comment` of the tool
  # policy refuses each call of the question tool of an Engineer, and its `use` line tells the Engineer to write the
  # question as a Card comment and end its turn. The TechLead still asks the Owner with the question tool: the Owner's
  # click grants (conductor#507). The Engineer's comment that starts with "Question:" gets the mark of a question, so
  # the Card waits on the TechLead (`Conductor.Core.Facts.Comments`).
  use ExUnit.Case, async: true

  alias Conductor.Authorizer
  alias Conductor.Authorizer.ToolPolicy
  alias Conductor.Core.Facts.Comments
  alias Conductor.Inputs.API.EngineerComment
  alias Conductor.Scope

  @engineer Scope.for_engineer("conductor#650")
  @tech_lead Scope.for_account("dendral-tech-lead", :tech_lead)

  defp question(input),
    do: %{tool: "AskUserQuestion", input: input, card: nil, labels: [], label_ids: %{}}

  @asks %{
    "questions" => [%{"question" => "Must the report name the merged commit?", "options" => []}]
  }

  test "the tool policy refuses each question dialog of an Engineer, and tells it to ask with a Card comment" do
    assert {:refused, :ask_with_comment, use} =
             Authorizer.authorize_command(@engineer, question(@asks), [])

    assert use =~ "comment on your Card"
    assert use =~ ~s("Question:")
    assert use =~ "end your turn"

    # A question with answers is refused too: the Engineer asks with no dialog at all.
    assert {:refused, :ask_with_comment, _use} =
             Authorizer.authorize_command(@engineer, question(Map.put(@asks, "answers", %{})), [])
  end

  test "the TechLead still asks the Owner with the question tool, and no grant lifts the Engineer's rule" do
    assert Authorizer.authorize_command(@tech_lead, question(@asks), []) == :ok
    assert ToolPolicy.rule(:ask_with_comment).grant == nil

    assert {:refused, :ask_with_comment, _use} =
             Authorizer.authorize_command(
               @engineer,
               question(@asks),
               [%{rule: "ask_with_comment", card: nil}]
             )
  end

  test "Claude Code's own settings of an Engineer deny the question tool, so a broken hook still refuses it" do
    assert "AskUserQuestion" in ToolPolicy.rule(:ask_with_comment).settings
    assert :ask_with_comment in Enum.map(Authorizer.deny_rules(:engineer), & &1.id)
    refute :ask_with_comment in Enum.map(Authorizer.deny_rules(:tech_lead), & &1.id)
  end

  test "each other tool call of an Engineer passes the rule" do
    for tool <- ["Bash", "Read", "mcp__gitea__issue_write"],
        do: refute(ToolPolicy.refuses?(:ask_with_comment, %{question(@asks) | tool: tool}))
  end

  test "an Engineer's comment that starts with \"Question:\" is a question that the Card keeps" do
    %{"body" => body} =
      EngineerComment.marked("mcp__gitea__issue_write", %{
        "method" => "add_comment",
        "body" => "Question: must the report name the merged commit?"
      })

    assert body =~ "<!-- from=engineer question -->"

    %{"body" => report} =
      EngineerComment.marked("mcp__gitea__issue_write", %{
        "method" => "add_comment",
        "body" => "Pushed."
      })

    assert report =~ "<!-- from=engineer -->"

    fact =
      Comments.of("conductor#650", [
        %{id: 1, body: report, on: :card},
        %{id: 2, body: body, on: :card}
      ])

    assert [%{id: 2}] = fact.comments
    assert fact.question == "Question: must the report name the merged commit?"

    # The TechLead's answer is a newer comment: the question is no longer open.
    answered =
      Comments.of("conductor#650", [
        %{id: 2, body: body, on: :card},
        %{id: 3, body: "Only the Card. <!-- from=tech-lead -->", on: :card}
      ])

    assert answered.question == nil
  end

  test "the Comments Fact keeps only the question form of an Engineer's mark, whatever the other form" do
    fact =
      Comments.of("conductor#650", [
        %{id: 1, body: "Pushed. <!-- from=engineer -->", on: :card},
        %{id: 2, body: "Pushed. <!-- from=engineer round=2 -->", on: :card},
        %{id: 3, body: "Question: which column? <!-- from=engineer question -->", on: :card}
      ])

    assert [%{id: 3}] = fact.comments
  end
end
