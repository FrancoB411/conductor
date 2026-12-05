defmodule Conductor.RetiredWords do
  @moduledoc """
  The word check (conductor#54): the build fails on a retired word, so one word names one thing everywhere. The one
  list of retired words is `priv/retired_words.txt`: one line each, the old word and the word that replaces it,
  separated by a comma. A line that starts with # is a comment.

  The check reads the files that git tracks, and the new files that git does not ignore, under `paths/0`. It skips
  the places that record words as they were: the decision log (`docs/decisions/`, whose README says not to edit an
  old record), the recorded real Gitea answers (`test/cassettes/`), the list itself, and the feature file of
  conductor#54, whose Story names a retired word as its example.

  A retired word counts only as a whole word: no letter or digit stands right before or after it. So the check finds a
  retired snake_case word at the end of a longer snake_case name, and a retired module name after a dot, but not a
  retired word at the end of a longer CamelCase name.

  `test/features/conductor_54_test.exs` runs the check on this clone, so `mix test` runs it in `mix precommit` and CI.
  """

  @list "priv/retired_words.txt"
  @paths ~w(lib guides docs priv test config ROADMAP.md)
  @skipped ["docs/decisions/", "test/cassettes/", @list, "test/features/conductor-54.feature"]

  @doc "The path of the list of retired words, relative to the root of the clone."
  def list, do: @list

  @doc "The paths that the check reads, relative to the root of the clone."
  def paths, do: @paths

  @doc """
  `:ok`, or `{:error, message}` for the git work tree `dir`. The message names each place of a retired word as
  `<file>:<line>: <old word> -> <new word>`.
  """
  def check(dir) do
    words = words(dir)

    found =
      for file <- files(dir),
          {line, number} <- dir |> Path.join(file) |> File.read!() |> lines(),
          {old, new} <- words,
          holds?(line, old),
          do: "#{file}:#{number}: #{old} -> #{new}"

    case found do
      [] ->
        :ok

      _ ->
        {:error,
         "A retired word is back. Write the new word of #{@list} in its place:\n" <>
           Enum.join(found, "\n")}
    end
  end

  @doc "The retired words of the list of `dir`, each with the word that replaces it, in the order of the list."
  def words(dir) do
    case File.read(Path.join(dir, @list)) do
      {:ok, text} ->
        for line <- String.split(text, "\n"),
            line = String.trim(line),
            line != "" and not String.starts_with?(line, "#"),
            [old, new] = String.split(line, ",", parts: 2),
            do: {String.trim(old), String.trim(new)}

      {:error, :enoent} ->
        []
    end
  end

  # The text files under the paths of the check, but the skipped places, sorted.
  defp files(dir) do
    {out, 0} =
      System.cmd("git", ["ls-files", "-co", "--exclude-standard", "--" | @paths], cd: dir)

    out
    |> String.split("\n", trim: true)
    |> Enum.uniq()
    |> Enum.reject(fn file -> Enum.any?(@skipped, &String.starts_with?(file, &1)) end)
    |> Enum.filter(&File.regular?(Path.join(dir, &1)))
    |> Enum.sort()
  end

  # Each line of a text file with its number; none for a file that is not text, such as an image.
  defp lines(text) do
    if String.valid?(text),
      do: text |> String.split("\n") |> Enum.with_index(1),
      else: []
  end

  defp holds?(line, word),
    do:
      String.contains?(line, word) and
        Regex.match?(~r/(?<![\p{L}\d])#{Regex.escape(word)}(?![\p{L}\d])/u, line)
end
