defmodule Conductor.RetiredWords do
  @moduledoc """
  The word check (conductor#54): the build fails on a retired word, so one word names one thing everywhere. CI runs it
  through `scripts/check-retired-words.exs` on every pull request, also one that changes only guides or docs. The one
  list of retired words is `priv/retired_words.txt`: one line each, the old word and the word that replaces it,
  separated by a comma. A line that starts with # is a comment.

  The check reads the files that git tracks, and the new files that git does not ignore, under lib, guides, docs, priv,
  test, config and ROADMAP.md. It skips the places that record words as they were: the decision log
  (`docs/decisions/`, whose README says not to edit an old record), the recorded real Gitea answers
  (`test/cassettes/`), the list itself, the feature file of conductor#54, whose Story names a retired word as its
  example, and the approved lists of the one-time branch cleanup (`priv/branch_cleanup/`, conductor#390), which name
  real branches, and a branch keeps its name.

  A retired word counts only as a whole word: no letter or digit stands right before or after it. So the check finds a
  retired snake_case word at the end of a longer snake_case name, and a retired module name after a dot, but not a
  retired word at the end of a longer CamelCase name.

  The script runs this module with plain `elixir`, before Mix fetches any dependency. So the module calls no other
  module of Conductor, and no dependency.
  """

  @list "priv/retired_words.txt"
  @paths ~w(lib guides docs priv test config ROADMAP.md)
  @skipped [
    "docs/decisions/",
    "test/cassettes/",
    @list,
    "test/features/conductor-54.feature",
    "priv/branch_cleanup/"
  ]

  @doc """
  The exit code and the lines of the check of the git work tree `dir`, the one function of the module.

  - Exit 1: a line that names the list, then one line `<file>:<line>: <old word> -> <new word>` for each place of a
    retired word. Exit 1 also when git cannot list the files.
  - Exit 0: one line that names the paths that the check read.
  """
  @spec check(Path.t()) :: {0 | 1, [String.t()]}
  def check(dir) do
    case System.cmd("git", ["ls-files", "-co", "--exclude-standard", "--" | @paths],
           cd: dir,
           stderr_to_stdout: true
         ) do
      {out, 0} -> out |> files(dir) |> report(words(dir))
      {out, _} -> {1, ["git ls-files failed: " <> String.trim(out)]}
    end
  end

  defp report(files, words) do
    found =
      for {file, text} <- files,
          {line, number} <- text |> String.split("\n") |> Enum.with_index(1),
          {old, new, word} <- words,
          Regex.match?(word, line),
          do: "#{file}:#{number}: #{old} -> #{new}"

    case found do
      [] -> {0, ["no retired word in " <> Enum.join(@paths, ", ")]}
      _ -> {1, ["A retired word is back. Write the new word of #{@list} in its place:" | found]}
    end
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

  # The text of each text file of the output of git, but the skipped places, sorted by path. The paths come from
  # `git ls-files` of the work tree that CI or the Engineer checked out, never from a Card or a user, so Sobelow's
  # traversal finding does not apply.
  # sobelow_skip ["Traversal.FileModule"]
  defp files(out, dir) do
    for file <- out |> String.split("\n", trim: true) |> Enum.uniq() |> Enum.sort(),
        not Enum.any?(@skipped, &String.starts_with?(file, &1)),
        {:ok, text} <- [File.read(Path.join(dir, file))],
        String.valid?(text),
        do: {file, text}
  end
end
