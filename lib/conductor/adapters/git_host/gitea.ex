defmodule Conductor.Adapters.GitHost.Gitea do
  @moduledoc """
  The Gitea module of the GitHost Adapter (guides/architecture/modules.md, section 7). It reads one Gitea project, the
  Board that config names by its title (`Conductor`), and merges only the Cards in its columns
  (docs/decisions/0004-gitea-adapter.md).

  A Card is `<repo>#<number>`, an issue of a repo of the org in config. A Gitea issue holds no project field, so
  `column/1` finds the Card from the project side: the project, its columns, then the issues of each column. `cards_in/1`
  lists the issues of one column. `move/2` moves an issue by its global id (not its number in the repo), and `add/2`
  adds an issue in no column to a column by its global id too.

  Config (`config :conductor, Conductor.Adapters.GitHost.Gitea`): `url`, `org`, `project`, `read_token` (the reads,
  the label, the move, the add and the comment),
  `merge_token` (the merge: only the reviewer and the Owner may merge), `req_options` (config/test.exs routes each
  request to `Req.Test`, which replays the cassette of the test) and `page_size` (the size of a page of a Gitea list,
  50 when it is not set).
  """

  @behaviour Conductor.Adapters.GitHost

  @limit 50

  # The target url of a commit status that a Gitea Actions job wrote: `/<org>/<repo>/actions/runs/<n>/jobs/<n>`.
  @actions_run ~r{/actions/runs/\d+/jobs/\d+\z}

  @impl true
  @doc "The column of the Board project that holds the Card, or `{:error, :not_in_project}`."
  @spec column(String.t()) :: {:ok, String.t()} | {:error, term()}
  def column(card) do
    with {:ok, board} <- board(),
         {:ok, column, _issue} <- locate(board, card),
         do: {:ok, column["title"]}
  end

  @impl true
  @doc "The Cards in the column titled `title` of the Board project, as `<repo>#<number>`, in the column's order."
  @spec cards_in(String.t()) :: {:ok, [String.t()]} | {:error, term()}
  def cards_in(title) do
    org = setting(:org)

    with {:ok, board} <- board(),
         {:ok, column} <- column_titled(board, title),
         {:ok, issues} <- all(issues_path(board, column)) do
      {:ok,
       for(
         %{"repository" => %{"full_name" => full_name}, "number" => number} <- issues,
         [^org, repo] <- [String.split(full_name, "/", parts: 2)],
         do: "#{repo}##{number}"
       )}
    end
  end

  @impl true
  @doc "Adds the label named `label` to the Card's issue (Gitea takes a label's name in place of its id)."
  @spec add_label(String.t(), String.t()) :: :ok | {:error, term()}
  def add_label(card, label) do
    {repo, number} = parse(card)
    path = "/api/v1/repos/#{setting(:org)}/#{repo}/issues/#{number}/labels"
    response = Req.post!(req(:read_token), url: path, json: %{labels: [label]})
    if response.status == 200, do: :ok, else: {:error, why(response)}
  end

  @impl true
  @doc "The text of the Card's issue, the names of its labels, and the time of its newest edit."
  @spec card(String.t()) :: {:ok, Conductor.Adapters.GitHost.card_text()} | {:error, term()}
  def card(card) do
    with {:ok, issue} <- issue(card),
         do:
           {:ok,
            %{
              body: issue["body"] || "",
              labels: Enum.map(issue["labels"] || [], & &1["name"]),
              updated_at: issue["updated_at"]
            }}
  end

  # The Card's issue, as Gitea's read of one issue gives it.
  defp issue(card) do
    {repo, number} = parse(card)
    get("/api/v1/repos/#{setting(:org)}/#{repo}/issues/#{number}", [])
  end

  @impl true
  @doc "The paths of the files that pull request `number` of the Card's repo changes, page by page."
  @spec changed_files(String.t(), pos_integer()) :: {:ok, [String.t()]} | {:error, term()}
  def changed_files(card, number) do
    {repo, _number} = parse(card)

    with {:ok, files} <- all("/api/v1/repos/#{setting(:org)}/#{repo}/pulls/#{number}/files"),
         do: {:ok, Enum.map(files, & &1["filename"])}
  end

  @impl true
  @doc "Writes a comment with the text `body` on the Card's issue."
  @spec add_comment(String.t(), String.t()) :: :ok | {:error, term()}
  def add_comment(card, body) do
    {repo, number} = parse(card)
    path = "/api/v1/repos/#{setting(:org)}/#{repo}/issues/#{number}/comments"
    response = Req.post!(req(:read_token), url: path, json: %{body: body})
    if response.status == 201, do: :ok, else: {:error, why(response)}
  end

  @impl true
  @doc """
  Moves the Card into the column titled `title` of the Board project. It reads the Card's column first: it moves
  nothing for a Card in no column of the project, and sends no move for a Card in that column already.
  """
  @spec move(String.t(), String.t()) :: :ok | {:error, term()}
  def move(card, title) do
    with {:ok, board} <- board(),
         {:ok, to} <- column_titled(board, title),
         {:ok, from, issue} <- in_board(board, card) do
      if from["id"] == to["id"], do: :ok, else: send_move(board, issue, to)
    end
  end

  @impl true
  @doc """
  Adds the Card, which is in no column of the Board project, to the column titled `title`. It reads the Card's column
  first: it sends no add for a Card in that column already, and refuses a Card in another column with
  `{:error, {:on_board, column}}` (`move/2` moves that Card). It finds the column by its title, never by its id.
  """
  @spec add(String.t(), String.t()) :: :ok | {:error, term()}
  def add(card, title) do
    with {:ok, board} <- board(),
         {:ok, %{"id" => to_id} = to} <- column_titled(board, title) do
      case locate(board, card) do
        {:error, :not_in_project} -> send_add(board, card, to)
        {:ok, %{"id" => ^to_id}, _issue} -> :ok
        {:ok, from, _issue} -> {:error, {:on_board, from["title"]}}
        error -> error
      end
    end
  end

  # Gitea adds an issue by its global id, which the issue's own read gives (`id`, not `number`).
  defp send_add(board, card, to) do
    with {:ok, issue} <- issue(card) do
      response = Req.post!(req(:read_token), url: "#{issues_path(board, to)}/#{issue["id"]}")
      if response.status == 201, do: :ok, else: {:error, why(response)}
    end
  end

  defp send_move(board, issue, to) do
    path = "#{board.path}/issues/#{issue["id"]}/move"
    response = Req.post!(req(:read_token), url: path, json: %{column_id: to["id"]})
    if response.status == 204, do: :ok, else: {:error, why(response)}
  end

  # The Board project: its id, the path of its API, and its columns in the Board's order.
  defp board do
    projects = "/api/v1/orgs/#{setting(:org)}/projects"

    with {:ok, project} <- project(projects),
         path = "#{projects}/#{project}",
         {:ok, columns} <- get("#{path}/columns", limit: @limit),
         do: {:ok, %{path: path, columns: Enum.sort_by(columns, &{&1["sorting"], &1["id"]})}}
  end

  defp column_titled(board, title) do
    case Enum.find(board.columns, &(&1["title"] == title)) do
      nil -> {:error, {:no_column, title}}
      column -> {:ok, column}
    end
  end

  defp issues_path(board, column), do: "#{board.path}/columns/#{column["id"]}/issues"

  # The column that holds the Card and the Card's issue, or `{:error, :not_in_project}`.
  defp locate(board, card),
    do:
      Enum.reduce_while(
        board.columns,
        {:error, :not_in_project},
        &in_column(&1, &2, board, card)
      )

  # Halts with the column and the issue when the column holds the Card, or with the error of the read.
  defp in_column(column, not_found, board, card) do
    {repo, number} = parse(card)

    case find(issues_path(board, column), [], &card_issue?(&1, repo, number)) do
      {:ok, nil} -> {:cont, not_found}
      read -> {:halt, with({:ok, issue} <- read, do: {:ok, column, issue})}
    end
  end

  defp in_board(board, card) do
    case locate(board, card) do
      {:error, :not_in_project} -> {:error, {:not_in_project, setting(:project)}}
      found -> found
    end
  end

  @impl true
  @doc """
  The pull request of the Card: the one whose body's first line is `Closes <repo>#<n>` (or `Closes <org>/<repo>#<n>`),
  open first, then merged, with the CI result of its newest commit. nil when the Card has none.

  The CI result counts only the statuses that a Gitea Actions job wrote (conductor#103). A status that a person or a
  script wrote, such as the `hold` of the old harness, does not change it. A cancelled run is no result, not red CI
  (conductor#108): when each red job of the commit was cancelled, and another job of the commit is pending, the CI
  result is `pending`.
  """
  @spec pull_request(String.t()) ::
          {:ok, Conductor.Adapters.GitHost.pull_request() | nil} | {:error, term()}
  def pull_request(card) do
    {repo, _number} = parse(card)

    with {:ok, pull} when pull != nil <- find_pull(card),
         sha = pull["head"]["sha"],
         {:ok, status} <-
           get("/api/v1/repos/#{setting(:org)}/#{repo}/commits/#{sha}/status", []) do
      {:ok,
       %{
         number: pull["number"],
         head: sha,
         ci: ci(status["statuses"] || []),
         merged: pull["merged"] == true
       }}
    end
  end

  # The CI result of the statuses of a commit that a Gitea Actions job wrote: nil with none, `failure` when one of them
  # failed or gave an error (each reader of the result treats the two alike), `success` when each one passed, and
  # `pending` for any other mix. Gitea counts a `skipped` or a `warning` job as passed, so they count as passed here
  # too. Gitea gives the newest status of each context only. A status with no link, such as `hold`, has the target url
  # "" and does not count.
  defp ci(statuses), do: statuses |> Enum.filter(&actions_job?/1) |> combined()

  defp actions_job?(%{"target_url" => url}), do: is_binary(url) and url =~ @actions_run
  defp actions_job?(_status), do: false

  defp combined([]), do: nil

  defp combined(statuses) do
    cond do
      Enum.any?(statuses, &red?/1) and not cancel_with_newer_run?(statuses) -> "failure"
      Enum.all?(statuses, &passed?/1) -> "success"
      true -> "pending"
    end
  end

  # A cancelled run is no result while a newer run goes on. A close and reopen of a pull request starts new runs on the
  # same commit, and CI's concurrency rule cancels the older runs. Gitea writes each cancelled job as a `failure`
  # status, `Canceled after <time>`. The result stays red when a job really failed, and when no job is pending: a
  # cancel with no newer run is red, so the Engineer hears of it.
  defp cancel_with_newer_run?(statuses),
    do:
      Enum.any?(statuses, &pending?/1) and
        statuses |> Enum.filter(&red?/1) |> Enum.all?(&cancelled?/1)

  # Each check of `in` is its own function: two of them in one `cond` give code that the `cover` of the tests cannot
  # compile again.
  defp red?(%{"status" => state}), do: state in ~w(error failure)
  defp passed?(%{"status" => state}), do: state in ~w(success skipped warning)
  defp pending?(%{"status" => state}), do: state == "pending"

  defp cancelled?(%{"description" => text}) when is_binary(text),
    do: String.starts_with?(text, "Canceled")

  defp cancelled?(_status), do: false

  @impl true
  @doc """
  Merges the Card's pull request at `head`, with the merge token. It reads the Card's column first, and merges nothing
  for a Card in no column of the Board project. The call names `head` (`head_commit_id`), so Gitea refuses the merge
  when the pull request has a newer commit.
  """
  @spec merge(String.t(), String.t()) :: :ok | {:error, term()}
  def merge(card, head) do
    {repo, _number} = parse(card)

    with {:ok, _column, _issue} <- in_project(card),
         {:ok, number} <- open_pull(card, head) do
      path = "/api/v1/repos/#{setting(:org)}/#{repo}/pulls/#{number}/merge"
      json = %{Do: "merge", head_commit_id: head}
      response = Req.post!(req(:merge_token), url: path, json: json)

      if response.status == 200, do: :ok, else: {:error, {:not_merged, head, why(response)}}
    end
  end

  defp in_project(card) do
    with {:ok, board} <- board(), do: in_board(board, card)
  end

  # The number of the Card's open pull request.
  defp open_pull(card, head) do
    with {:ok, pull} <- find_pull(card) do
      case pull do
        %{"state" => "open", "number" => number} -> {:ok, number}
        _merged_or_none -> {:error, {:not_merged, head, "#{card} has no open pull request"}}
      end
    end
  end

  defp find_pull(card) do
    {repo, _number} = parse(card)
    path = "/api/v1/repos/#{setting(:org)}/#{repo}/pulls"
    closes = closes(card)

    case find(path, [state: "open"], closes) do
      {:ok, nil} ->
        find(path, [state: "closed"], &(closes.(&1) and &1["merged"] == true))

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

  defp project(path) do
    title = setting(:project)

    with {:ok, project} <- find(path, [state: "open"], &(&1["title"] == title)),
         do: if(project, do: {:ok, project["id"]}, else: {:error, {:no_project, title}})
  end

  # The first item of a Gitea list that `match?` holds, page by page; nil after the last page.
  # shortcut: reads every page until a match, the Poller card may cache the project and its columns
  defp find(path, params, match?, page \\ 1) do
    size = page_size()

    with {:ok, items} <- get(path, params ++ [limit: size, page: page]) do
      case Enum.find(items, match?) do
        nil when length(items) < size -> {:ok, nil}
        nil -> find(path, params, match?, page + 1)
        item -> {:ok, item}
      end
    end
  end

  # Every item of a Gitea list, page by page.
  defp all(path, page \\ 1) do
    size = page_size()

    with {:ok, items} <- get(path, limit: size, page: page),
         {:ok, rest} <- rest(items, size, path, page),
         do: {:ok, items ++ rest}
  end

  # The items of the pages after a full page; none after a page that is not full.
  defp rest(items, size, _path, _page) when length(items) < size, do: {:ok, []}
  defp rest(_items, _size, path, page), do: all(path, page + 1)

  # A Gitea answer other than 200 is an error that names it; no answer at all raises.
  defp get(path, params) do
    response = Req.get!(req(:read_token), url: path, params: params)
    if response.status == 200, do: {:ok, response.body}, else: {:error, why(response)}
  end

  defp req(token) do
    headers = if key = setting(token), do: [authorization: "token #{key}"], else: []

    [base_url: setting(:url), retry: false, headers: headers]
    |> Keyword.merge(setting(:req_options) || [])
    |> Req.new()
  end

  defp page_size, do: setting(:page_size) || @limit

  defp why(response), do: "Gitea answered #{response.status}: #{inspect(response.body)}"

  defp parse(card) do
    [repo, number] = String.split(card, "#", parts: 2)
    {repo, String.to_integer(number)}
  end

  defp setting(key), do: :conductor |> Application.get_env(__MODULE__, []) |> Keyword.get(key)
end
