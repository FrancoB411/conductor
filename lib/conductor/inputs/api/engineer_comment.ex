defmodule Conductor.Inputs.API.EngineerComment do
  @moduledoc """
  Adds the mark `<!-- from=engineer -->` to each comment that an Engineer writes with the Gitea tools (conductor#350).
  Conductor, the TechLead and the Engineers write with one Git host account, so only the mark tells Conductor that an
  Engineer wrote a comment (`Conductor.Core.Facts.Comments`), and Conductor then never tells the Engineer of its own
  comment. The Engineer's PreToolUse hook (`Conductor.Inputs.API.HookRoute`) gives Claude Code the input with the
  mark, so no Engineer can forget it.

  The comment writes are `mcp__gitea__issue_write` with the method `add_comment` or `edit_comment`, and
  `mcp__gitea__pull_request_review_write` with the method `reply_comment`, or `create` with a body. A body that holds
  the mark already keeps it once, as it is.
  """

  @mark "<!-- from=engineer -->"

  @comment_writes %{
    "mcp__gitea__issue_write" => ["add_comment", "edit_comment"],
    "mcp__gitea__pull_request_review_write" => ["create", "reply_comment"]
  }

  @doc "The input of the call of `tool` with the mark at the end of its comment, or nil when it needs no mark."
  @spec marked(String.t(), map()) :: map() | nil
  def marked(tool, %{"method" => method, "body" => body} = input)
      when is_binary(body) and body != "" do
    if method in Map.get(@comment_writes, tool, []) and not (body =~ "<!-- from=engineer"),
      do: %{input | "body" => String.trim_trailing(body) <> "\n\n" <> @mark}
  end

  def marked(_tool, _input), do: nil
end
