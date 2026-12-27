defmodule Conductor.Core.DataActs do
  @moduledoc """
  Finds each place of a text in which data acts, such as "the Card waits" (conductor#786), as a pure function. Code and
  people act; data contains, is or has. A sentence that gives an action to data hides who or what really acts.

  A place is a word of `@data` right before a word of `@actions`, with one space between them. When `of`, `in` or `for`
  comes before the data in the same clause, the place does not count: in "the Engineer of the Card waits", the Engineer
  waits. A clause ends at a punctuation mark or at the end of the line.

  Code, text in quotation marks and links never count: a quote is the words of someone else, and a link often contains
  the title of a Card.

  Two word lists give the same answer each time, and the Owner can read them. They miss each word that is not on them.
  """

  alias Conductor.Core.Helpers.Prose

  @data ~w(Card file table row comment list setting guide text line label branch commit folder message note)

  # "runs" is left out: most of its places are a plural noun, as in "after 1,000 Card runs".
  @actions ~w(holds keeps waits says knows wants gets gives takes goes moves starts stops leaves stays)

  # The place, with the one word before it, so that the reader finds it: "The Card waits".
  @place Regex.compile!(
           "(?:[\\p{L}']+ )?\\b(?i:#{Enum.join(@data, "|")}) (?:#{Enum.join(@actions, "|")})\\b",
           "u"
         )

  # A quoted text, in double, curly or single quotation marks; a link; and a bare URL. An apostrophe opens no quote.
  @skipped ~r/"[^"\n]*"|“[^”\n]*”|(?<![\p{L}\p{N}])'[^'\n]+'(?![\p{L}\p{N}])|!?\[[^\]\n]*\]\([^)\n]*\)|https?:\/\/\S+/u

  @clause_end ~r/[.,;:!?)|—–](?=\s)|\(/u
  @actor_before ~r/\b(?:of|in|for)\b/i

  @doc ~S"""
  Each place of `text` in which data acts, in order: the words, and the number of the line, from 1.

      iex> Conductor.Core.DataActs.find("All done.\nThe Card waits in Review.")
      [{"The Card waits", 2}]
      iex> Conductor.Core.DataActs.find("The Engineer of the Card waits. The Card contains a Story.")
      []
  """
  @spec find(String.t()) :: [{String.t(), pos_integer()}]
  def find(text) do
    {prose, _code} = Prose.split(text)

    for {line, number} <- prose |> String.split("\n") |> Enum.with_index(1),
        clause <- line |> String.replace(@skipped, "") |> String.split(@clause_end),
        [{start, length}] <- Regex.scan(@place, clause, return: :index),
        not (clause |> binary_part(0, start + length) |> String.match?(@actor_before)) do
      {binary_part(clause, start, length), number}
    end
  end
end
