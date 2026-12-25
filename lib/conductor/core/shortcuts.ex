defmodule Conductor.Core.Shortcuts do
  @moduledoc """
  The shortcut tags that a Card fixes, and the comment that records each search for them (conductor#198;
  guides/architecture/validation-and-review.md, section 6).

  The TechLead or the Owner lists the tags on a line of the Card's text: `Fixes shortcuts: [sc-...] (<repo>)`, with one
  or more ids. A line with no `(<repo>)` names the Card's own repo. The FindShortcuts Command searches the code for
  each tag and writes one comment, which ends with the marker that the GitHost Sensor reads back:
  `<!-- shortcuts commit=<commit> listed=<tags> stays=<tags> -->`. Each tag is `<repo>/<id>`, and Conductor writes
  each comment once and never edits it (guides/architecture/card-lifecycle.md, section 5).
  """

  alias Conductor.Core.Facts.Shortcuts

  @line ~r/^\s*Fixes shortcuts:(.*)$/m
  @id ~r/\[(sc-[0-9a-f]{8})\]/
  @repo ~r/\(([\w.-]+)\)\s*$/
  @marker ~r/<!-- shortcuts commit=(\S+) listed=(\S*) stays=(\S*) -->/

  @typedoc "A listed tag that stays in the code: the tag, and the file and line that hold it."
  @type found :: %{tag: String.t(), path: String.t(), line: pos_integer()}

  @doc "The `Shortcuts` Fact of `card` from its text `body` and the texts of Conductor's comments on it."
  @spec fact(String.t(), String.t(), [String.t()]) :: Shortcuts.t()
  def fact(card, body, comments),
    do: %Shortcuts{
      card: card,
      listed: listed(card, body),
      search: comments |> searches() |> List.last()
    }

  @doc """
  The tags that the `Fixes shortcuts:` lines of `body`, the text of `card`, list: each `<repo>/<id>`, sorted, each
  once.
  """
  @spec listed(String.t(), String.t()) :: [String.t()]
  def listed(card, body) do
    [own_repo, _number] = String.split(card, "#", parts: 2)

    tags =
      for [_line, rest] <- Regex.scan(@line, body),
          repo = repo(rest, own_repo),
          [_tag, id] <- Regex.scan(@id, rest),
          uniq: true,
          do: repo <> "/" <> id

    Enum.sort(tags)
  end

  defp repo(rest, own_repo) do
    case Regex.run(@repo, rest) do
      [_match, repo] -> repo
      nil -> own_repo
    end
  end

  @doc "The repo and the id of `tag`, a tag `<repo>/<id>`."
  @spec split(String.t()) :: {String.t(), String.t()}
  def split(tag) do
    [repo, id] = String.split(tag, "/", parts: 2)
    {repo, id}
  end

  @doc """
  The comment of the search of `commit` for `listed`, the tags the Card lists, which found `found`: the tags that stay,
  each with its file and line.
  """
  @spec text(String.t(), [String.t()], [found()]) :: String.t()
  def text(commit, listed, found) do
    stays = found |> Enum.map(& &1.tag) |> Enum.uniq() |> Enum.sort()

    """
    #{headline(commit, found)}

    <!-- shortcuts commit=#{commit} listed=#{Enum.join(listed, ",")} stays=#{Enum.join(stays, ",")} -->
    """
  end

  defp headline(commit, []),
    do:
      "Conductor searched commit #{commit} for the shortcut tags that this Card fixes: none stays, so NoShortcuts passes."

  defp headline(commit, found) do
    lines =
      for %{tag: tag, path: path, line: line} <- found do
        {repo, id} = split(tag)

        # An Engineer names the file: its path starts no marker in a comment that Conductor signs (conductor#760).
        "- [#{id}] (#{repo}): #{String.replace(path, "<!--", "&lt;!--")}:#{line}"
      end

    """
    Conductor searched commit #{commit} for the shortcut tags that this Card fixes. These tags stay, so Conductor does not merge the Card:

    #{Enum.join(lines, "\n")}

    The Engineer removes each tag and pushes.\
    """
  end

  @doc """
  The comment that Conductor writes when the files of a listed repo hold `bytes`, more than the GitHost reads for one
  search of `commit`. It has no marker: no search exists, so `NoShortcuts` gives Fail.
  """
  @spec too_big(String.t(), pos_integer()) :: String.t()
  def too_big(commit, bytes),
    do: """
    Conductor did not search commit #{commit} for the shortcut tags that this Card fixes: the files of a listed repo hold #{bytes} bytes, more than Conductor reads for one search. NoShortcuts gives Fail, so Conductor does not merge the Card. The Owner raises `archive_limit`, or removes the Card's `Fixes shortcuts:` line. <!-- from=conductor -->
    """

  @doc """
  The searches that the markers of `comments` record, oldest first. Each comment is a text that Conductor wrote on the
  Card, and a comment with no marker counts for nothing.
  """
  @spec searches([String.t()]) :: [Shortcuts.search()]
  def searches(comments) do
    for comment <- comments,
        [_marker, commit, listed, stays] <- Regex.scan(@marker, comment),
        do: %{commit: commit, listed: tags(listed), stays: tags(stays)}
  end

  defp tags(text), do: String.split(text, ",", trim: true)
end
