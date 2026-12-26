defmodule Conductor.Commands.FindShortcuts do
  @moduledoc """
  Searches the code for the shortcut tags that a Card fixes, and writes the result as one comment on the Card
  (conductor#198; guides/architecture/validation-and-review.md, section 6). It is the fix Command of the Check
  `NoShortcuts`. The CommandPicker picks it once for each commit and list of tags: it names both (`head`, `listed`),
  and ObanUniqueJob drops a repeat of the same two (conductor#574). The Card text is context, not input: no key holds
  it (conductor#526).

  It lists the tags of the Card text with `Conductor.Core.Shortcuts`: the job holds the Card text of the Facts
  (`CommandPicker.with_card_text/2`, conductor#526), so the Command reads no Card from the GitHost. It runs no
  search when the Card lists none, when a search of that commit and list exists already, or when the pull request has a newer commit: the search
  of that commit comes with its own Event. Otherwise it reads the files of each listed repo through the GitHost: the
  Card's own repo at the newest commit of the pull request, and any other repo at its master. It finds each tag with
  `Conductor.ShortcutTags`, the reader of the format check of CI, so both checks find a tag by one rule. The comment
  names each tag that stays with its file and line, and ends with the marker that the GitHost Sensor reads back as the
  Card's `Shortcuts` Fact. When a repo's files are too big to search, it writes that on the Card with no marker and
  ends: `NoShortcuts` gives Fail, and Conductor does not merge the Card.

  It asks the Authorizer first; only the system Scope and the Owner may run the search.
  """

  use Conductor.Command,
    name: :find_shortcuts,
    params: [card: "card", head: "head", card_text: "card_text"],
    optional: [listed: "listed"],
    input: [:head, :listed]

  alias Conductor.Adapters.GitHost
  alias Conductor.Authorizer
  alias Conductor.Core.Shortcuts
  alias Conductor.Scope
  alias Conductor.ShortcutTags

  @doc """
  Searches the newest commit `head` of `card` once for the tags that `card_text`, the Card text of the Facts, lists,
  and writes the result on the Card.
  """
  @spec run(Scope.t(), %{card: String.t(), head: String.t(), card_text: String.t()}) ::
          :ok | {:error, term()}
  def run(%Scope{} = scope, %{card: card, head: head} = params) do
    with :ok <- Authorizer.authorize(scope, :find_shortcuts, card),
         {:search, listed} <- to_search(params),
         {:ok, %{head: ^head}} <- GitHost.pull_request(card),
         {:ok, found} <- find(card, head, listed) do
      GitHost.add_marker(card, Shortcuts.text(head, listed, found))
    else
      other -> ended(card, head, other)
    end
  end

  # The pull request moved on, or has none: the search of the newer commit comes with its own Event.
  defp ended(_card, _head, {:ok, _newer_or_none}), do: :ok
  defp ended(_card, _head, :searched), do: :ok

  # Oban would try the same archive with no end: the Card shows why it holds, and a new commit searches again.
  defp ended(card, head, {:error, {:archive, {:too_big, bytes}}}),
    do: GitHost.add_comment(card, Shortcuts.too_big(head, bytes))

  defp ended(_card, _head, error), do: error

  # The tags that the Card's text lists, and one read of its comments; `:searched` when it lists none, or when a
  # search of `head` for them exists.
  defp to_search(%{card: card, head: head, card_text: card_text}) do
    with {:ok, %{texts: comments}} <- GitHost.markers(card) do
      listed = Shortcuts.listed(card, card_text)
      searches = Shortcuts.searches(comments)
      searched? = Enum.any?(searches, &(&1.commit == head and &1.listed == listed))
      if listed == [] or searched?, do: :searched, else: {:search, listed}
    end
  end

  # The listed tags that stay, each with its file and line, from one read of each listed repo: the Card's own repo at
  # `head`, and any other repo at its master.
  defp find(card, head, listed) do
    [own_repo, _number] = String.split(card, "#", parts: 2)
    refs = fn repo -> if repo == own_repo, do: head, else: "master" end

    listed
    |> Enum.group_by(&elem(Shortcuts.split(&1), 0))
    |> Enum.reduce_while({:ok, []}, fn {repo, tags}, {:ok, found} ->
      case stays(repo, refs.(repo), tags) do
        {:ok, more} -> {:cont, {:ok, found ++ more}}
        error -> {:halt, error}
      end
    end)
  end

  defp stays(repo, ref, tags) do
    with {:ok, files} <- GitHost.archive(repo, ref),
         do:
           {:ok,
            for(
              %{id: id, path: path, line: line} <- ShortcutTags.tags_in(files),
              tag = repo <> "/" <> to_string(id),
              tag in tags,
              do: %{tag: tag, path: path, line: line}
            )}
  end
end
