defmodule Mix.Tasks.Conductor.RepairLinks do
  @shortdoc "Closes each open Card whose merged pull request Gitea does not link to it (conductor#160)"
  @moduledoc """
  The one-time repair of conductor#160, which the operator runs once at the deploy of the Card, in the run copy:

      mix conductor.repair_links [--report <repo>#<n>]

  Before conductor#160, Conductor took a Card's pull request by a rule of its own, and the TechLead's watch asked
  Engineers to write `Closes conductor#<n>`, a form that Gitea does not link. So some Cards stayed open after the merge
  of their pull request. For each open Card of the Board's repos (the repos of the Cards in the Board's columns), the
  repair reads the Card's pull request through the GitHost Adapter, by Gitea's own link:

  - A Card that Gitea links to a pull request needs nothing.
  - A Card with a merged pull request on its branch and no link: the repair writes a comment that names the pull
    request, closes the Card, and moves it to Done (or adds it to Done when it is in no column).
  - A Card with an open pull request on its branch and no link: the repair lists it. The `pull-request-unlinked` Stop
    tells the watch, and its Engineer writes `Closes #<n>` on the first line.

  It changes no pull request, and a second run changes nothing: a closed Card is not open. It prints its result, and
  with `--report` it writes the result as a comment on that Card too.
  """
  use Mix.Task
  use Conductor.Boundaries.Declare, classify_to: Conductor.Adapters

  alias Conductor.Adapters.GitHost

  @columns ~w(Draft Build Review Done)

  @requirements ["app.config"]

  @impl true
  def run(args) do
    {options, _rest} = OptionParser.parse!(args, strict: [report: :string])
    {:ok, _apps} = Application.ensure_all_started(:req)

    result =
      for repo <- board_repos(),
          %{card: card} <- open_cards(repo),
          reduce: %{closed: [], open: []} do
        result -> repair(card, result)
      end

    report = report(result)
    Mix.shell().info(report)
    if card = options[:report], do: :ok = GitHost.add_comment(card, report)
    :ok
  end

  # The repos of the Cards in the Board's columns.
  defp board_repos do
    @columns
    |> Enum.flat_map(fn column ->
      {:ok, cards} = GitHost.cards_in(column)
      cards
    end)
    |> Enum.map(&(&1 |> String.split("#") |> hd()))
    |> Enum.uniq()
  end

  defp open_cards(repo) do
    {:ok, cards} = GitHost.open_cards(repo)
    cards
  end

  defp repair(card, result) do
    case GitHost.pull_request(card) do
      {:ok, %{number: nil, unlinked: pull}} ->
        %{result | open: result.open ++ [{card, pull}]}

      {:ok, nil} ->
        {:ok, merged} = GitHost.merged_on_branch(card)
        if merged, do: close(card, merged, result), else: result

      {:ok, _linked} ->
        result
    end
  end

  defp close(card, pull, result) do
    :ok =
      GitHost.add_comment(
        card,
        "Pull request ##{pull} on this Card's branch is merged, but Gitea did not link it to this Card, so the " <>
          "merge did not close it. The repair of conductor#160 closes the Card and moves it to Done."
      )

    :ok = GitHost.close(card)
    :ok = to_done(card)
    %{result | closed: result.closed ++ [{card, pull}]}
  end

  defp to_done(card) do
    case GitHost.move(card, "Done") do
      {:error, {:not_in_project, _project}} -> GitHost.add(card, "Done")
      moved -> moved
    end
  end

  defp report(%{closed: closed, open: open}) do
    """
    The repair of conductor#160 ran.

    Cards closed, each with a merged pull request on its branch that Gitea did not link:
    #{lines(closed, &"- #{elem(&1, 0)}: pull request ##{elem(&1, 1)}")}

    Cards with an open pull request on its branch that Gitea does not link (its Engineer writes `Closes #<n>`):
    #{lines(open, &"- #{elem(&1, 0)}: pull request ##{elem(&1, 1)}")}
    """
  end

  defp lines([], _line), do: "- none"
  defp lines(items, line), do: Enum.map_join(items, "\n", line)
end
