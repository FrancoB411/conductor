defmodule Conductor.Core.DataActs do
  @moduledoc """
  Finds each place of a text in which data acts, such as "the Card waits" (conductor#786), as a pure function. Code and
  people act; data contains, is or has. In such a sentence, a reader cannot see who or what really acts.

  A place is a word of `@data` right before a word of `@actions`, with one space between them. When `of`, `in` or `for`
  is before the data in the same clause, the module skips the place: in "the Engineer of the Card waits", the Engineer
  waits. The end of a clause is a punctuation mark or the end of the line.

  The module skips code, text in quotation marks and links: a quote is the words of someone else, and a link often
  contains the title of a Card.

  Two callers use it: the Stop hook, for a reply of the TechLead, and the word check of CI, for the guides, the prompts
  and AGENTS.md (conductor#787). CI loads this file with plain `elixir`, before Mix fetches any dependency. So the module
  calls no dependency, and no module of Conductor but its helper `Prose`, which the script loads too.

  With two word lists, the module gives the same answer each time, and the Owner can read the lists. The module misses
  each word that is not on them.
  """

  alias Conductor.Core.Helpers.Prose

  @data ~w(Card file table row comment list setting guide text line label branch commit folder message note)

  # Never add "runs": in most of its places it is a plural noun, as in "after 1,000 Card runs".
  @actions ~w(holds keeps waits says knows wants gets gives takes goes moves starts stops leaves stays)

  # The place, with the one word before it, so that the reader finds it: "The Card waits".
  @place Regex.compile!(
           "(?:[\\p{L}']+ )?\\b(?i:#{Enum.join(@data, "|")}) (?:#{Enum.join(@actions, "|")})\\b",
           "u"
         )

  # A text in double, curly or single quotation marks; a link; and a bare URL. An apostrophe is no quotation mark.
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
