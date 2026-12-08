defmodule Conductor.Inputs.API.EngineerCommentTest do
  # conductor#350: each comment that an Engineer writes with the Gitea tools holds the mark from=engineer once.
  use ExUnit.Case, async: true

  alias Conductor.Inputs.API.EngineerComment

  @mark "<!-- from=engineer -->"

  defp input(method, body),
    do: %{"method" => method, "owner" => "dendral", "repo" => "conductor", "body" => body}

  test "each comment write of the Gitea tools gets the mark once, at the end" do
    for {tool, method} <- [
          {"mcp__gitea__issue_write", "add_comment"},
          {"mcp__gitea__issue_write", "edit_comment"},
          {"mcp__gitea__pull_request_review_write", "create"},
          {"mcp__gitea__pull_request_review_write", "reply_comment"}
        ] do
      assert %{"body" => body, "repo" => "conductor"} =
               EngineerComment.marked(tool, input(method, "Done.\n"))

      assert body == "Done.\n\n" <> @mark
      # A second pass adds nothing: the comment holds the mark once.
      assert EngineerComment.marked(tool, input(method, body)) == nil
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
