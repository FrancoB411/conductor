defmodule Conductor.Adapters.GitHost.Gitea do
  @moduledoc """
  The Gitea module of the GitHost Adapter (guides/architecture/modules.md, section 7). It reads one Gitea project, the
  Board that config names by its title (`Conductor`), and merges only the Cards in its columns
  (docs/decisions/0004-gitea-adapter.md).

  A Card is `<repo>#<number>`, an issue of a repo of the org in config. A Gitea issue holds no project field, so
  `column/1` finds the Card from the project side: the project, its columns, then the issues of each column.

  Config (`config :conductor, Conductor.Adapters.GitHost.Gitea`): `url`, `org`, `project`, `read_token` (the reads),
  `merge_token` (the merge: only the reviewer and the Owner may merge) and `req_options` (the tests pass a cassette
  plug). Each function also takes `req_options` last.
  """

  @behaviour Conductor.Adapters.GitHost

  @limit 50

  @impl true
  @doc "The column of the Board project that holds the Card, or `{:error, :not_in_project}`."
  @spec column(String.t(), keyword()) :: {:ok, String.t()} | {:error, term()}
  def column(card, req_options \\ []) do
    project_path = "/api/v1/orgs/#{setting(:org)}/projects"

    with {:ok, project} <- project(project_path, req_options),
         path = "#{project_path}/#{project}/columns",
         {:ok, columns} <- get(path, [limit: @limit], req_options) do
      columns
      |> Enum.sort_by(&{&1["sorting"], &1["id"]})
      |> Enum.reduce_while({:error, :not_in_project}, &in_column(&1, &2, path, card, req_options))
    end
  end

  # Halts with the column's title when the column holds the Card.
  defp in_column(column, not_found, path, card, req_options) do
    {repo, number} = parse(card)

    case find("#{path}/#{column["id"]}/issues", [], &card_issue?(&1, repo, number), req_options) do
      {:ok, nil} -> {:cont, not_found}
      {:ok, _issue} -> {:halt, {:ok, column["title"]}}
      error -> {:halt, error}
    end
  end

  @impl true
  @doc """
  The pull request of the Card: the one whose body's first line is `Closes <repo>#<n>` (or `Closes <org>/<repo>#<n>`),
  open first, then merged, with the combined CI result of its newest commit. nil when the Card has none.
  """
  @spec pull_request(String.t(), keyword()) ::
          {:ok, Conductor.Adapters.GitHost.pull_request() | nil} | {:error, term()}
  def pull_request(card, req_options \\ []) do
    {repo, _number} = parse(card)

    with {:ok, pull} when pull != nil <- find_pull(card, req_options),
         sha = pull["head"]["sha"],
         {:ok, status} <-
           get("/api/v1/repos/#{setting(:org)}/#{repo}/commits/#{sha}/status", [], req_options) do
      {:ok,
       %{number: pull["number"], head: sha, ci: status["state"], merged: pull["merged"] == true}}
    end
  end

  @impl true
  @doc """
  Merges the Card's pull request at `head`, with the merge token. It reads the Card's column first, and merges nothing
  for a Card in no column of the Board project. The call names `head` (`head_commit_id`), so Gitea refuses the merge
  when the pull request has a newer commit.
  """
  @spec merge(String.t(), String.t(), keyword()) :: :ok | {:error, term()}
  def merge(card, head, req_options \\ []) do
    {repo, _number} = parse(card)

    with {:column, {:ok, _column}} <- {:column, column(card, req_options)},
         {:ok, %{"number" => number}} <- open_pull(card, req_options) do
      path = "/api/v1/repos/#{setting(:org)}/#{repo}/pulls/#{number}/merge"

      case Req.post(req(:merge_token, req_options),
             url: path,
             json: %{Do: "merge", head_commit_id: head}
           ) do
        {:ok, %{status: 200}} -> :ok
        other -> {:error, {:not_merged, head, why(other)}}
      end
    else
      {:column, {:error, :not_in_project}} -> {:error, {:not_in_project, setting(:project)}}
      {:column, error} -> error
      {:ok, nil} -> {:error, {:not_merged, head, "#{card} has no open pull request"}}
      error -> error
    end
  end

  defp open_pull(card, req_options) do
    case find_pull(card, req_options) do
      {:ok, %{"state" => "open"} = pull} -> {:ok, pull}
      {:ok, _merged_or_none} -> {:ok, nil}
      error -> error
    end
  end

  defp find_pull(card, req_options) do
    {repo, _number} = parse(card)
    path = "/api/v1/repos/#{setting(:org)}/#{repo}/pulls"
    closes = closes(card)

    case find(path, [state: "open"], closes, req_options) do
      {:ok, nil} ->
        find(path, [state: "closed"], &(closes.(&1) and &1["merged"] == true), req_options)

      found ->
        found
    end
  end

  # Whether the first line of the pull request's body closes `card`.
  defp closes(card) do
    {repo, number} = parse(card)

    pattern =
      ~r/\ACloses (?:#{Regex.escape(setting(:org))}\/)?#{Regex.escape(repo)}##{number}(?!\d)/

    fn pull ->
      (pull["body"] || "") |> String.split("\n", parts: 2) |> hd() |> String.match?(pattern)
    end
  end

  defp card_issue?(issue, repo, number),
    do:
      issue["number"] == number and
        get_in(issue, ["repository", "full_name"]) == "#{setting(:org)}/#{repo}"

  defp project(path, req_options) do
    title = setting(:project)

    case find(path, [state: "open"], &(&1["title"] == title), req_options) do
      {:ok, %{"id" => id}} -> {:ok, id}
      {:ok, nil} -> {:error, {:no_project, title}}
      error -> error
    end
  end

  # The first item of a Gitea list that `match?` holds, page by page; nil after the last page.
  # shortcut: reads every page until a match, the Poller card may cache the project and its columns
  defp find(path, params, match?, req_options, page \\ 1) do
    with {:ok, items} <- get(path, params ++ [limit: @limit, page: page], req_options) do
      case Enum.find(items, match?) do
        nil when length(items) < @limit -> {:ok, nil}
        nil -> find(path, params, match?, req_options, page + 1)
        item -> {:ok, item}
      end
    end
  end

  defp get(path, params, req_options) do
    case Req.get(req(:read_token, req_options), url: path, params: params) do
      {:ok, %{status: 200, body: body}} -> {:ok, body}
      other -> {:error, why(other)}
    end
  end

  defp req(token, req_options) do
    headers = if key = setting(token), do: [authorization: "token #{key}"], else: []

    [base_url: setting(:url), retry: false, headers: headers]
    |> Keyword.merge(setting(:req_options) || [])
    |> Keyword.merge(req_options)
    |> Req.new()
  end

  defp why({:ok, %{status: status, body: %{"message" => message}}}),
    do: "Gitea answered #{status}: #{message}"

  defp why({:ok, %{status: status}}), do: "Gitea answered #{status}"
  defp why({:error, exception}), do: "Gitea did not answer: #{Exception.message(exception)}"

  defp parse(card) do
    [repo, number] = String.split(card, "#", parts: 2)
    {repo, String.to_integer(number)}
  end

  defp setting(key), do: :conductor |> Application.get_env(__MODULE__, []) |> Keyword.get(key)
end
