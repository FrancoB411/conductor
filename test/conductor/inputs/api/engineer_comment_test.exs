defmodule Conductor.Inputs.API.EngineerCommentTest do
  # conductor#350: each comment that an Engineer writes with the Gitea tools holds the mark from=engineer once.
  use ExUnit.Case, async: true

  alias Conductor.Inputs.API.EngineerComment

  @mark "<!-- from=engineer -->"
  @question_mark "<!-- from=engineer question -->"
  @write "mcp__gitea__issue_write"

  defp input(method, body),
    do: %{"method" => method, "owner" => "dendral", "repo" => "conductor", "body" => body}

  test "each comment write of the Gitea tools gets the mark once, at the end" do
    for {tool, method} <- [
          {"mcp__gitea__issue_write", "add_comment"},
          {"mcp__gitea__issue_write", "edit_comment"},
          {"mcp__gitea__pull_request_review_write", "create"},
          {"mcp__gitea__pull_request_review_write", "submit"},
          {"mcp__gitea__pull_request_review_write", "reply_comment"}
        ] do
      assert %{"body" => body, "repo" => "conductor"} =
               EngineerComment.marked(tool, input(method, "Done.\n"))

      assert body == "Done.\n\n" <> @mark
      # A second pass adds nothing: the comment holds the mark once.
      assert EngineerComment.marked(tool, input(method, body)) == nil
    end
  end

  test "a submitted review gets the mark on its text, and a review with no text stays with none" do
    submit = %{"method" => "submit", "pull_number" => 3, "review_id" => 9, "state" => "COMMENT"}
    tool = "mcp__gitea__pull_request_review_write"

    assert %{"body" => "Looks good.\n\n" <> @mark, "review_id" => 9} =
             EngineerComment.marked(tool, Map.put(submit, "body", "Looks good."))

    assert EngineerComment.marked(tool, submit) == nil
    assert EngineerComment.marked(tool, Map.put(submit, "body", "")) == nil
  end

  test "each inline comment of a new review gets the mark once" do
    tool = "mcp__gitea__pull_request_review_write"

    input = %{
      "method" => "create",
      "pull_number" => 3,
      "comments" => [
        %{"path" => "lib/a.ex", "new_line_num" => 4, "body" => "Rename this."},
        %{"path" => "lib/b.ex", "new_line_num" => 7, "body" => "Done. " <> @mark}
      ]
    }

    assert %{"comments" => [first, second]} = marked = EngineerComment.marked(tool, input)

    assert first == %{
             "path" => "lib/a.ex",
             "new_line_num" => 4,
             "body" => "Rename this.\n\n" <> @mark
           }

    assert second == Enum.at(input["comments"], 1)
    refute Map.has_key?(marked, "body")
    assert EngineerComment.marked(tool, marked) == nil
  end

  # conductor#695: the comment 56512 of Dendral-Platform#832 held the plain mark before its question.
  test "a question gets the question mark once, in place of each mark that the Engineer wrote" do
    text = "Question: which report?\n\nThe Card names two."
    marked = text <> "\n\n" <> @question_mark

    for body <- [
          text,
          @mark <> "\n" <> text,
          @mark <> text,
          "<!-- from=engineer conductor#212 -->\n" <> text,
          @question_mark <> "\n" <> @mark <> "\n" <> text,
          text <> "\n\n" <> @mark
        ] do
      assert %{"body" => ^marked} = EngineerComment.marked(@write, input("add_comment", body))
    end

    # A second pass adds nothing, and an HTML comment of another kind stays.
    assert EngineerComment.marked(@write, input("edit_comment", marked)) == nil

    assert %{"body" => "<!-- a\nnote -->\nquestion: why?\n\n" <> @question_mark} =
             EngineerComment.marked(
               @write,
               input("add_comment", "<!-- a\nnote -->\nquestion: why?")
             )
  end

  test "a comment that only quotes the word Question: later in its text gets the plain mark" do
    for text <- [
          "Done. I read \"Question: which report?\" again.",
          "Done.\nQuestion: is the old word.",
          "<!-- note --> Done. --> Question: is the old word."
        ] do
      assert %{"body" => body} = EngineerComment.marked(@write, input("add_comment", text))
      assert body == text <> "\n\n" <> @mark

      own = @mark <> "\n" <> text
      assert EngineerComment.marked(@write, input("add_comment", own)) == nil
    end
  end

  test "a comment that holds a mark of the Engineer already keeps its text" do
    for body <- [@mark <> "\nDone.", "Done. <!-- from=engineer conductor#212 -->"] do
      assert EngineerComment.marked("mcp__gitea__issue_write", input("add_comment", body)) == nil
    end
  end

  test "a call that writes no comment needs no mark" do
    assert EngineerComment.marked("mcp__gitea__issue_write", input("create", "A new issue.")) ==
             nil

    assert EngineerComment.marked("mcp__gitea__pull_request_write", input("create", "Closes #1")) ==
             nil

    assert EngineerComment.marked("mcp__gitea__pull_request_review_write", input("create", "")) ==
             nil

    assert EngineerComment.marked("mcp__gitea__issue_write", %{"method" => "add_labels"}) == nil
    assert EngineerComment.marked("Bash", %{"command" => "ls"}) == nil
  end
end
