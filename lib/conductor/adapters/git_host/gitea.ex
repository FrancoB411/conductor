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

  # Halts with the column's title when the column holds the Card, or with the error of the read.
  defp in_column(column, not_found, path, card, req_options) do
    {repo, number} = parse(card)

    case find("#{path}/#{column["id"]}/issues", [], &card_issue?(&1, repo, number), req_options) do
      {:ok, nil} -> {:cont, not_found}
      read -> {:halt, with({:ok, _issue} <- read, do: {:ok, column["title"]})}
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

    with {:ok, _column} <- in_project(card, req_options),
         {:ok, number} <- open_pull(card, head, req_options) do
      path = "/api/v1/repos/#{setting(:org)}/#{repo}/pulls/#{number}/merge"
      json = %{Do: "merge", head_commit_id: head}
      response = Req.post!(req(:merge_token, req_options), url: path, json: json)

      # shortcut: no recorded answer of a merge that works (the reviewer token was not at hand), a cassette of the
      # throwaway pull request from cassette-branch into cassette-master tests the 200
      if response.status == 200, do: :ok, else: {:error, {:not_merged, head, why(response)}}
    end
  end

  defp in_project(card, req_options) do
    case column(card, req_options) do
      {:error, :not_in_project} -> {:error, {:not_in_project, setting(:project)}}
      read -> read
    end
  end

  # The number of the Card's open pull request.
  defp open_pull(card, head, req_options) do
    with {:ok, pull} <- find_pull(card, req_options) do
      case pull do
        %{"state" => "open", "number" => number} -> {:ok, number}
        _merged_or_none -> {:error, {:not_merged, head, "#{card} has no open pull request"}}
      end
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

    with {:ok, project} <- find(path, [state: "open"], &(&1["title"] == title), req_options),
         do: if(project, do: {:ok, project["id"]}, else: {:error, {:no_project, title}})
  end

  # The first item of a Gitea list that `match?` holds, page by page; nil after the last page. `page_size:` in
  # `req_options` sets the page size (default #{@limit}).
  # shortcut: reads every page until a match, the Poller card may cache the project and its columns
  defp find(path, params, match?, req_options, page \\ 1) do
    size = Keyword.get(req_options, :page_size, @limit)

    with {:ok, items} <- get(path, params ++ [limit: size, page: page], req_options) do
      case Enum.find(items, match?) do
        nil when length(items) < size -> {:ok, nil}
        nil -> find(path, params, match?, req_options, page + 1)
        item -> {:ok, item}
      end
    end
  end

  # A Gitea answer other than 200 is an error that names it; no answer at all raises.
  defp get(path, params, req_options) do
    response = Req.get!(req(:read_token, req_options), url: path, params: params)
    if response.status == 200, do: {:ok, response.body}, else: {:error, why(response)}
  end

  defp req(token, req_options) do
    headers = if key = setting(token), do: [authorization: "token #{key}"], else: []

    [base_url: setting(:url), retry: false, headers: headers]
    |> Keyword.merge(setting(:req_options) || [])
    |> Keyword.merge(Keyword.delete(req_options, :page_size))
    |> Req.new()
  end

  defp why(response), do: "Gitea answered #{response.status}: #{inspect(response.body)}"

  defp parse(card) do
    [repo, number] = String.split(card, "#", parts: 2)
    {repo, String.to_integer(number)}
  end

  defp setting(key), do: :conductor |> Application.get_env(__MODULE__, []) |> Keyword.get(key)
end
