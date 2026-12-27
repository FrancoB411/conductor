defmodule Conductor.RetiredWords do
  @moduledoc """
  The word check (conductor#54): the build fails on a retired word, so one word names one thing everywhere. CI runs it
  through `scripts/check-retired-words.exs` on every pull request, also one that changes only guides or docs. The one
  list of retired words is `priv/retired_words.txt`: one line each, the old word and the word that replaces it,
  separated by a comma. A line that starts with # is a comment.

  The check reads the files that git tracks, and the new files that git does not ignore, under lib, guides, docs, priv,
  test, config and ROADMAP.md. It skips the places that record words as they were: the decision log
  (`docs/decisions/`, whose README says not to edit an old record), the recorded real Gitea answers
  (`test/cassettes/`), the list itself, and the feature file of conductor#54, whose Story names a retired word as its
  example.

  A retired word counts only as a whole word: no letter or digit stands right before or after it. So the check finds a
  retired snake_case word at the end of a longer snake_case name, and a retired module name after a dot, but not a
  retired word at the end of a longer CamelCase name.

  The same check refuses a guide or a prompt in which data acts, such as "the Card waits" (conductor#787): each AI
  session reads these texts at its start, and copies their language. It reads the files under guides and priv/prompts, and
  AGENTS.md. The script gives it `Conductor.Core.DataActs.find/1`, which finds the places. The Stop hook uses the same
  function for the replies of the TechLead, so one pair of word lists is enough.

  The script runs this module with plain `elixir`, before Mix fetches any dependency. So the module calls no other
  module of Conductor, and no dependency.
  """

  @list "priv/retired_words.txt"
  @paths ~w(lib guides docs priv test config ROADMAP.md)
  @skipped [
    "docs/decisions/",
    "test/cassettes/",
    @list,
    "test/features/conductor-54.feature"
  ]

  # The texts that an AI session reads at its start, in which no data acts.
  @session_texts ~w(guides AGENTS.md priv/prompts)

  @doc """
  The exit code and the lines of the check of the git work tree `dir`, the one function of the module. `find_data_acts`
  gives each place of a text in which data acts: the words, and the number of the line.

  - Exit 1: for the retired words, a line that names the list, then one line `<file>:<line>: <old word> -> <new word>`
    for each place. For the data that acts, a line that states the rule, then one line `<file>:<line>: <words>` for each
    place. Exit 1 also when git cannot list the files.
  - When one of the two parts finds nothing, one line names the paths that it read. Exit 0: both parts found nothing.
  """
  @spec check(Path.t(), (String.t() -> [{String.t(), pos_integer()}])) :: {0 | 1, [String.t()]}
  def check(dir, find_data_acts) do
    with {:ok, files} <- files(dir, @paths),
         {:ok, session_texts} <- files(dir, @session_texts) do
      {words_code, words_lines} = files |> retired(words(dir)) |> report(:retired_words)
      {acts_code, acts_lines} = session_texts |> data_acts(find_data_acts) |> report(:data_acts)
      {max(words_code, acts_code), words_lines ++ acts_lines}
    else
      {:error, why} -> {1, ["git ls-files failed: " <> why]}
    end
  end

  defp retired(files, words) do
    for {file, text} <- files,
        {line, number} <- text |> String.split("\n") |> Enum.with_index(1),
        {old, new, word} <- words,
        Regex.match?(word, line),
        do: "#{file}:#{number}: #{old} -> #{new}"
  end

  defp data_acts(files, find) do
    for {file, text} <- files,
        {words, number} <- find.(text),
        do: "#{file}:#{number}: #{words}"
  end

  defp report([], :retired_words), do: {0, ["no retired word in " <> Enum.join(@paths, ", ")]}
  defp report([], :data_acts), do: {0, ["no data acts in " <> Enum.join(@session_texts, ", ")]}

  defp report(found, :retired_words),
    do: {1, ["A retired word is back. Write the new word of #{@list} in its place:" | found]}

  defp report(found, :data_acts) do
    {1,
     [
       "Data acts in a guide or a prompt. Name the code or the person that acts. Data contains, is or has:"
       | found
     ]}
  end

  # The old word, the new word and the whole-word pattern of each line of the list, in the order of the list. The path
  # is the fixed list under the work tree that CI or the Engineer checked out, so Sobelow's traversal finding does not
  # apply.
  # sobelow_skip ["Traversal.FileModule"]
  defp words(dir) do
    case File.read(Path.join(dir, @list)) do
      {:ok, text} ->
        for line <- String.split(text, "\n"),
            line = String.trim(line),
            line != "" and not String.starts_with?(line, "#"),
            [old, new] = line |> String.split(",", parts: 2) |> Enum.map(&String.trim/1),
            do: {old, new, ~r/(?<![\p{L}\d])#{Regex.escape(old)}(?![\p{L}\d])/u}

      {:error, _} ->
        []
    end
  end

  # The text of each text file that git lists under `paths`, but the skipped places, sorted by path. The paths come from
  # `git ls-files` of the work tree that CI or the Engineer checked out, never from a Card or a user, so Sobelow's
  # traversal finding does not apply.
  # sobelow_skip ["Traversal.FileModule"]
  defp files(dir, paths) do
    case System.cmd("git", ["ls-files", "-co", "--exclude-standard", "--" | paths],
           cd: dir,
           stderr_to_stdout: true
         ) do
      {out, 0} ->
        {:ok,
         for file <- out |> String.split("\n", trim: true) |> Enum.uniq() |> Enum.sort(),
             not Enum.any?(@skipped, &String.starts_with?(file, &1)),
             {:ok, text} <- [File.read(Path.join(dir, file))],
             String.valid?(text) do
           {file, text}
         end}

      {out, _} ->
        {:error, String.trim(out)}
    end
  end
end
