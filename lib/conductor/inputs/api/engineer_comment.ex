defmodule Conductor.Inputs.API.EngineerComment do
  @moduledoc """
  Adds the mark `<!-- from=engineer -->` to each comment that an Engineer writes with the Gitea tools (conductor#350).
  Conductor, the TechLead and the Engineers write with one Git host account, so only the mark tells Conductor that an
  Engineer wrote a comment (`Conductor.Core.Facts.Comments`), and Conductor then never tells the Engineer of its own
  comment. The Engineer's PreToolUse hook (`Conductor.Inputs.API.PreToolUseRoute`) gives Claude Code the input with
  the mark, so no Engineer can forget it.

  The comment writes:

  - `mcp__gitea__issue_write` with the method `add_comment` or `edit_comment`: its `body`;
  - `mcp__gitea__pull_request_review_write` with the method `create`, `submit` or `reply_comment`: its `body`, the text
    of the review or of the reply; and for `create`, the `body` of each inline comment in `comments`.

  Each text that holds the mark already keeps it once, as it is. An empty or missing text stays empty: a review with
  no text gets none.

  A comment whose text starts with `Question:`, after any HTML comments, is the Engineer's question to the TechLead
  (conductor#650): it gets the mark `<!-- from=engineer question -->` once. The mark takes the place of each mark that
  the Engineer wrote itself, as `Conductor.Core.Facts.Comments` drops a comment with a plain mark (conductor#695). The
  tool policy refuses an Engineer's question dialog (`ask_with_comment`),
  so the Engineer asks on the Card, and the Card then waits on the TechLead (`Conductor.Core.Facts.Comments`).
  """

  @mark "<!-- from=engineer -->"
  @question_mark "<!-- from=engineer question -->"

  # The start of the text of an Engineer's question, in any case, after any white space and any HTML comments.
  @question ~r/\A(?:\s|<!--(?:(?!-->).)*-->)*question:/is

  # Each mark of an Engineer, with the white space around it.
  @engineer_mark ~r/\s*<!-- from=engineer\b(?:(?!-->).)*-->\s*/s

  @comment_writes %{
    "mcp__gitea__issue_write" => ["add_comment", "edit_comment"],
    "mcp__gitea__pull_request_review_write" => ["create", "submit", "reply_comment"]
  }

  @doc "The input of the call of `tool` with the mark at the end of each comment, or nil when it needs no mark."
  @spec marked(String.t(), map()) :: map() | nil
  def marked(tool, %{"method" => method} = input) do
    if method in Map.get(@comment_writes, tool, []) do
      new = input |> mark_body() |> mark_inline()
      if new != input, do: new
    end
  end

  def marked(_tool, _input), do: nil

  defp mark_body(%{"body" => body} = input), do: %{input | "body" => mark(body)}
  defp mark_body(input), do: input

  defp mark_inline(%{"comments" => comments} = input) when is_list(comments),
    do: %{input | "comments" => Enum.map(comments, &mark_body/1)}

  defp mark_inline(input), do: input

  defp mark(body) when is_binary(body) and body != "" do
    cond do
      body =~ @question ->
        body
        |> String.replace(@engineer_mark, "\n\n")
        |> String.trim_leading()
        |> put_mark(@question_mark)

      body =~ "<!-- from=engineer" ->
        body

      true ->
        put_mark(body, @mark)
    end
  end

  defp mark(body), do: body

  defp put_mark(body, mark), do: String.trim_trailing(body) <> "\n\n" <> mark
end
