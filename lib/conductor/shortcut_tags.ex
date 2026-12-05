defmodule Conductor.ShortcutTags do
  @moduledoc """
  The format check of the shortcut tags (conductor#119), which CI runs through `scripts/check-shortcut-tags.sh`. The one
  home of the format in code; [Validation and Review, section
  6](../../guides/architecture/validation-and-review.md#6-shortcut-tags) gives it in words:
  `shortcut: [sc-xxxxxxxx] <the ceiling>; the upgrade path is <repo>#<n>`. It follows `Harness.Sensors.ShortcutTagReader`
  of harness#400.

  A tag starts on a line whose text, after its indent and an optional comment mark (`#`, `//`, `/*`, `*`, `--`), starts
  with `shortcut:`. It runs over the next lines of the same indent and mark, up to a blank one or the next tag, so an
  upgrade Card on the second line counts. A `shortcut:` later in a line (a doc that quotes one) is no tag.

  The script runs this module with plain `elixir`, before Mix fetches any dependency, so CI checks a pull request that
  changes only text too. So the module calls no other module of Conductor, and no dependency. It reads only the files
  that git tracks, never the network, so it gives the same answer with or without Gitea.

  The FindShortcuts Command reads the tags of the files of one commit with `tags_in/1`, so the fix check `NoShortcuts`
  finds a tag by the same rule as the format check (conductor#198).
  """

  @start ~r/\A(\s*(?:#+|\/\/|\/\*+|\*|--)?\s*)shortcut:(.*)\z/
  @id ~r/\A\s*\[(sc-[0-9a-f]{8})\]/
  @upgrade ~r/the upgrade path is (.*)\z/
  @card ~r/[A-Za-z][\w.-]*#\d+/
  # the end of an Elixir doc, which ends a tag in it
  @doc_end String.duplicate(~s("), 3)
  # recorded answers of outside services: Card texts that quote tags, never code
  @skipped ["test/cassettes/"]

  @doc """
  The exit code and the lines of the check of the git work tree `dir`.

  - Exit 1: one line `<file>:<line>: <problem>` for each tag with no id `[sc-xxxxxxxx]` right after `shortcut:`, or
    with no upgrade Card (`the upgrade path is <repo>#<n>`), then a count. Exit 1 also when git cannot list the files.
  - Exit 0: one line that names each upgrade Card the tags name, so the Engineer can check on Gitea that each is open.

  A file in `test/cassettes/`, a file that is no text and a file that cannot be read hold no tag.
  """
  @spec check(Path.t()) :: {0 | 1, [String.t()]}
  def check(dir) do
    case System.cmd("git", ["ls-files", "-z"], cd: dir, stderr_to_stdout: true) do
      {out, 0} ->
        out
        |> String.split(<<0>>, trim: true)
        |> Enum.flat_map(&tags_of(dir, &1))
        |> report()

      {out, _} ->
        {1, ["git ls-files failed: " <> String.trim(out)]}
    end
  end

  @doc """
  The tags of `files`, each `{path, text}`, as the check reads them: each with its path, its first line, its id and its
  upgrade Card, or nil for each. The FindShortcuts Command reads the files of a commit with it (conductor#198). A file
  in `test/cassettes/` and a file that is no text hold no tag.
  """
  @spec tags_in([{String.t(), binary()}]) :: [
          %{
            path: String.t(),
            line: pos_integer(),
            id: String.t() | nil,
            upgrade_card: String.t() | nil
          }
        ]
  def tags_in(files) do
    for {path, text} <- files,
        not Enum.any?(@skipped, &String.starts_with?(path, &1)),
        String.valid?(text),
        tag <- tags(text),
        do: Map.put(tag, :path, path)
  end

  # The tags of the file `path` of `dir`, each with its path. `path` comes from `git ls-files` of the work tree that CI
  # or the Engineer checked out, never from a Card or a user, so Sobelow's traversal finding does not apply.
  # sobelow_skip ["Traversal.FileModule"]
  defp tags_of(dir, path) do
    case File.read(Path.join(dir, path)) do
      {:ok, text} -> tags_in([{path, text}])
      {:error, _} -> []
    end
  end

  defp report(tags) do
    case Enum.flat_map(tags, &problems/1) do
      [] when tags == [] ->
        {0, ["no shortcut tag"]}

      [] ->
        cards = tags |> Enum.map(& &1.upgrade_card) |> Enum.uniq() |> Enum.sort()
        {0, ["every shortcut tag has its id and its upgrade Card: " <> Enum.join(cards, ", ")]}

      problems ->
        {1, Enum.map(problems, &elem(&1, 1)) ++ [count(problems)]}
    end
  end

  defp count(problems) do
    failing = problems |> Enum.map(&elem(&1, 0)) |> Enum.uniq()
    files = failing |> Enum.map(& &1.path) |> Enum.uniq()

    "shortcut tags that fail the form of guides/architecture/validation-and-review.md, section 6: " <>
      "#{length(failing)}, in #{length(files)} file(s)"
  end

  defp problems(tag) do
    for problem <- [
          tag.id == nil && "the shortcut tag has no id [sc-xxxxxxxx] after shortcut:",
          tag.upgrade_card == nil &&
            "the shortcut tag names no upgrade Card (the upgrade path is <repo>#<n>)"
        ],
        is_binary(problem),
        do: {tag, "#{tag.path}:#{tag.line}: #{problem}"}
  end

  # The tags of `text`, in the order of its lines: each with its first line (from 1), its id and its upgrade Card, or
  # nil for each.
  defp tags(text) do
    lines = String.split(text, ~r/\r?\n/)

    lines
    |> Enum.with_index(1)
    |> Enum.flat_map(fn {line, n} ->
      case Regex.run(@start, line) do
        [_, prefix, rest] -> [tag(n, prefix, rest, Enum.drop(lines, n))]
        nil -> []
      end
    end)
  end

  defp tag(n, prefix, rest, after_lines) do
    more =
      after_lines
      |> Enum.take_while(&continues?(&1, prefix))
      |> Enum.map(&String.slice(&1, String.length(prefix)..-1//1))

    words = Enum.map_join([rest | more], " ", &String.trim/1) |> String.trim()

    %{line: n, id: match(@id, words), upgrade_card: upgrade_card(words)}
  end

  # a line of the same indent and mark, not blank after them, and no new tag
  defp continues?(line, prefix) do
    String.starts_with?(line, prefix) and
      String.trim(String.slice(line, String.length(prefix)..-1//1)) != "" and
      leading_space(line) == leading_space(prefix) and
      not Regex.match?(@start, line) and
      not String.starts_with?(String.trim_leading(line), @doc_end)
  end

  defp leading_space(text), do: String.length(text) - String.length(String.trim_leading(text))

  # the last Card that the upgrade path names, so `the upgrade path is <how>, <repo>#<n>` names <repo>#<n>
  defp upgrade_card(words) do
    case Regex.run(@upgrade, words) do
      [_, how] -> @card |> Regex.scan(how) |> List.flatten() |> List.last()
      nil -> nil
    end
  end

  defp match(regex, words) do
    case Regex.run(regex, words) do
      [_, value] -> value
      nil -> nil
    end
  end
end
