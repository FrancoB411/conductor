defmodule Conductor.Core.Refusals do
  @moduledoc """
  The rules of a refusal by the AI Coding Tool's own guard (conductor#222; docs/decisions/20261205191436-a-guard-refusal-is-a-wait.md), as pure functions: the line of the Card that names the refused call, the text of its Wait, and the
  prompt that answers it.

  **The Card's line.** A line of the Card names the call when it holds a word of the call. The words of the call are
  the words of its command, but its first word (the program, such as `npm`), its flags, the words of fewer than 3
  characters and a few common verbs (`@verbs`), and the words of its description that look like a name: a word with
  a digit or one of `_ . / @ -` in it. So `npm install left-pad` gives the word `left-pad`, and `mix deps.get`,
  described as "Get the new dependency lazy_html", gives `deps.get` and `lazy_html`. The line with the most such words
  is the Card's line; of two such lines, the first one. A call that no line names gives no line: the Engineer finds
  another way by itself, and no Wait starts.

  **The answer.** A prompt of the TechLead or of the Owner to the Engineer, or a `tell_engineer` that is done, after
  the refusal, answers it: the person decided. It answers the refusal also when the Engineer ended its turn before the
  next Clock Fact (conductor#492). A prompt of Conductor answers nothing.
  """

  alias Conductor.Core.Facts.Engineer
  alias Conductor.Core.Facts.Refusal

  @verbs ~w(install add get run update upgrade remove the and for with from into)

  # A word: a letter, digit or one of `_ @ /` first and a letter or digit last, with `. : + -` between.
  @word ~r/[\w@\/](?:[\w@\/.:+-]*\w)?/u

  @doc ~S"""
  The line of `body`, the text of a Card, that names the refused `call`, trimmed; nil when no line names it.

      iex> body = "### Plan\n- Run `mix test`.\n- Install the npm package `left-pad`.\n"
      iex> Conductor.Core.Refusals.line(body, %{command: "npm install --save left-pad", description: nil})
      "- Install the npm package `left-pad`."
      iex> Conductor.Core.Refusals.line(body, %{command: "npm install", description: "Get left-pad"})
      "- Install the npm package `left-pad`."
      iex> Conductor.Core.Refusals.line(body, %{command: "rm -rf /tmp/x", description: "Clean up"})
      nil
  """
  @spec line(String.t(), %{command: String.t(), description: String.t() | nil}) ::
          String.t() | nil
  def line(body, call) do
    words = call_words(call)

    {line, count} =
      body
      |> String.split("\n")
      |> Enum.map(&String.trim/1)
      |> Enum.reduce({nil, 0}, fn line, {_best, best} = acc ->
        count = MapSet.size(MapSet.intersection(words, words(line)))
        if count > best, do: {line, count}, else: acc
      end)

    if count > 0, do: line
  end

  @doc ~S"""
  The text of the Wait of `refusal`: the refused call, the reason of the guard and the Card's line.

      iex> refusal = %Conductor.Core.Facts.Refusal{card: "c#1", tool: "Bash", command: "npm install left-pad",
      ...>   reason: "[Undermining Oversight]", at: 0, line: "- Install `left-pad`."}
      iex> Conductor.Core.Refusals.text(refusal)
      "The AI Coding Tool's own guard refused `npm install left-pad`: [Undermining Oversight]. No setting of Conductor lifts this refusal, so a person decides. The Card names the call on this line:\n> - Install `left-pad`."
  """
  @spec text(Refusal.t()) :: String.t()
  def text(%Refusal{} = refusal),
    do:
      "The AI Coding Tool's own guard refused `#{refusal.command}`: #{refusal.reason}. " <>
        "No setting of Conductor lifts this refusal, so a person decides. " <>
        "The Card names the call on this line:\n> #{refusal.line}"

  @doc """
  The time at which a person answered `refusal`, or nil while nobody did (conductor#492): the first answer after the
  refusal, of the newest prompt of the TechLead or of the Owner to `engineer`, the Card's Engineer or nil
  (`prompted_at`, whatever hook came after it), and `told`, the time of the newest `tell_engineer` that is done, or nil.
  A prompt of Conductor answers nothing.
  """
  @spec answer(Refusal.t(), Engineer.t() | nil, DateTime.t() | nil) :: DateTime.t() | nil
  def answer(%Refusal{at: at}, engineer, told) do
    [engineer && engineer.prompted_at, told]
    |> Enum.filter(&(&1 != nil and DateTime.to_unix(&1) > at))
    |> Enum.min(DateTime, fn -> nil end)
  end

  # The words of a call that can name it: those of its command but the first one and the flags, and those of its
  # description that look like a name.
  defp call_words(%{command: command, description: description}) do
    from_command =
      command
      |> String.split()
      |> Enum.drop(1)
      |> Enum.reject(&String.starts_with?(&1, "-"))
      |> Enum.join(" ")
      |> words()

    from_description =
      for word <- words(description || ""), word =~ ~r/[\d_.\/@-]/, into: MapSet.new(), do: word

    from_command
    |> MapSet.union(from_description)
    |> MapSet.filter(&naming?/1)
  end

  # True when `word` can name a call: 3 characters or more, and no common verb. A named function, not an `or` in a
  # capture: Erlang's `cover` cannot instrument that `or`, and the coverage run of CI fails (conductor#222).
  defp naming?(word) when word in @verbs, do: false
  defp naming?(word), do: String.length(word) >= 3

  defp words(text),
    do: for([word] <- Regex.scan(@word, String.downcase(text)), into: MapSet.new(), do: word)
end
