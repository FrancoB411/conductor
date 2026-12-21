defmodule Conductor.Core.Notices do
  @moduledoc """
  Decides which Inputs of a Card in Build its Engineer must hear of, when and once (conductor#57;
  docs/decisions/20261205222218-inputs-reach-the-engineer.md). An Input is a change of the Card state that the Engineer
  must act on: a change of the Card text, or a new Comment of the Owner or the TechLead on the Card or its pull
  request (`Conductor.Core.Facts.Comments`). A changed Check result or CI result reaches the Engineer by the fix of its
  Check already: the prompt of a red CI, or the Fresh Start of a failed code review.

  `of/4` compares the saved Facts of a Card with its new Facts, and gives one notice for each Input: the key that names
  the Input once, its kind, and its detail. The kind names the prompt of the notice, which the AI Session Adapter fills:
  `card_changed` (the detail names each section that changed, but never the Read-back: the Engineer writes it itself,
  conductor#677), `new_comment` or `new_pull_request_comment` (the detail
  is the Comment's text). The key of a Card text names the hash of the new text and the time of the Card's newest
  edit, so the same text read again gives no second notice. The key of a Comment names its id on the Git host.

  A Card whose saved Facts hold no Card text, or no Comments, gives no notice for them: the first read after the start
  of Conductor, or after the first read of a Card, is the state that the Engineer reads by itself at its start.

  A notice is one line. A Comment's text goes in it with its HTML comments left out, each run of white space as one
  space, and at most 2,000 characters, so the AI Coding Tool gets one prompt with no line break, and a marker such as
  `from=tech-lead` does not name the sender of the prompt (`Conductor.Inputs.Sensors.Engineers`).
  """

  alias Conductor.Core.Facts.Comments

  @typedoc "One notice: the key that names its Input once, the kind of the Input, and its detail."
  @type notice :: %{key: String.t(), input: String.t(), detail: String.t()}

  # The most characters of a Comment that a notice holds.
  @most 2000

  @doc """
  The notices for a Card `card` whose Facts go from `saved` to `facts`, at the Stage `stage`: none when the Card is
  not in Build. A Card text change comes first, then each new Comment, oldest first.
  """
  @spec of(String.t(), map(), map(), atom()) :: [notice()]
  def of(_card, saved, facts, :build), do: text_change(saved, facts) ++ new_comments(saved, facts)
  def of(_card, _saved, _facts, _stage), do: []

  defp text_change(%{card: %{body: before}}, %{card: %{body: body} = now}) do
    case changed_sections(normal(before), normal(body)) do
      [] ->
        []

      changed ->
        [
          %{
            key: "text:" <> digest(normal(body)) <> "@" <> to_string(now.updated_at),
            input: "card_changed",
            detail: Enum.join(changed, ", ")
          }
        ]
    end
  end

  defp text_change(_saved, _facts), do: []

  defp new_comments(%{comments: %{comments: before}}, %{comments: %{comments: now}}) do
    seen = MapSet.new(before, & &1.id)

    for comment <- now,
        not MapSet.member?(seen, comment.id),
        # An Engineer's own question is no Input of the Engineer (conductor#650).
        not Comments.question?(comment),
        do: %{key: "comment:#{comment.id}", input: kind(comment), detail: one_line(comment.body)}
  end

  defp new_comments(_saved, _facts), do: []

  defp kind(%{on: :pull_request}), do: "new_pull_request_comment"
  defp kind(_comment), do: "new_comment"

  # The text of a Comment as one line: no HTML comment, one space for each run of white space, and at most @most
  # characters.
  defp one_line(body) do
    text =
      body
      |> String.replace(~r/<!--.*?-->/s, "")
      |> String.split()
      |> Enum.join(" ")

    if String.length(text) > @most,
      do: String.slice(text, 0, @most) <> " (cut short: read the whole comment)",
      else: text
  end

  # The name of each section whose text changed, came or went: its `###` heading, or "the opening text" for the text
  # before the first heading. The order of the new text comes first, then each section that went. The Read-back does
  # not count (conductor#677).
  defp changed_sections(before, body) do
    old = before |> sections() |> Enum.reject(&read_back?/1)
    new = body |> sections() |> Enum.reject(&read_back?/1)
    if old == new, do: [], else: names(old, new)
  end

  defp names(old, new) do
    old_map = Map.new(old)
    new_map = Map.new(new)

    changed = for {name, text} <- new, Map.get(old_map, name) != text, do: name
    gone = for {name, _text} <- old, not Map.has_key?(new_map, name), do: name

    case Enum.uniq(changed ++ gone) do
      [] -> ["the order of the sections"]
      names -> names
    end
  end

  # The Engineer writes the Read-back itself, before any code: its edit is no Input of the Engineer.
  defp read_back?({heading, _text}), do: heading == "Read-back"

  # The sections of a Card text, in order: `{heading, text}`, with "the opening text" first when the text holds any.
  defp sections(body) do
    [opening | rest] = String.split(body, ~r/^### /m)

    headed =
      for section <- rest do
        [heading | text] = String.split(section, "\n", parts: 2)
        {String.trim(heading), String.trim(Enum.join(text))}
      end

    if String.trim(opening) == "",
      do: headed,
      else: [{"the opening text", String.trim(opening)} | headed]
  end

  # The kind of line end and the spaces at the end of a line do not count, as in `Conductor.Core.Approval`.
  defp normal(body), do: body |> String.replace("\r\n", "\n") |> String.replace(~r/[ \t]+$/m, "")

  defp digest(text),
    do: :crypto.hash(:sha256, text) |> Base.encode16(case: :lower) |> binary_part(0, 12)
end
