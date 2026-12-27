defmodule Conductor.Adapters.GitHost.Gitea do
  @moduledoc """
  The Gitea module of the GitHost Adapter (guides/architecture/modules.md, section 7). It reads one Gitea project, the
  Board that config names by its title (`Conductor`), and merges only the Cards in its columns
  (docs/decisions/0004-gitea-adapter.md).

  A Card is `<repo>#<number>`, an issue of a repo of the org in config. A Gitea issue holds no project field, so
  `column/1` finds the Card from the project side: the project, its columns, then the issues of each column. `cards_in/1`
  lists the issues of one column. `move/2` moves an issue by its global id (not its number in the repo), and `add/2`
  adds an issue in no column to a column by its global id too.

  The Adapter finds the Board once, and keeps the ids of the project and its columns for 10 minutes
  (`Conductor.Adapters.GitHost.Gitea.BoardIds`, conductor#123). It never keeps the Cards of a column. When an answer
  shows that the kept ids can be wrong, the Adapter finds the Board again in the same call. Such an answer is a 404, a
  title that no kept column has, or a Card that no kept column contains. When the Board has other columns now, the
  Adapter asks once more with them. Otherwise the first answer stands.

  For the roadmap graph (conductor#73), `open_cards/2` lists the open issues of one milestone of a repo, `open_cards_in/1` the open issues of one column of the Board with their milestones (conductor#465),
  `milestone/2` reads a milestone with the count of its open and closed issues (conductor#302), `close_milestone/2`
  closes it (conductor#425), `blockers/1` reads the
  dependencies of an issue (`link_blocker/2` and `unlink_blocker/2` write and remove one, conductor#338), `file/3` reads a file on a branch, and `write_file/5` writes a file straight onto a branch,
  with no pull request, and makes the branch from master when it is missing (conductor#161).

  For the Checks of conductor#122, `column_since/1` reads the column of a Card that another Card waits on and the time
  it entered that column, and `required_checks/3` reads the jobs of the CI files of a repo.

  `archive/2` reads the files of one commit from Gitea's archive of it, for the search of the shortcut tags that a Card
  fixes (conductor#198).

  `update_branch/1` updates the branch of a Card's open pull request from master, with Gitea's update of a pull request
  (conductor#49). `pull_request/1` names the newest commit of master when the branch lacks it (`behind`): Gitea's
  compare API counts the master commits that the head lacks (conductor#495).

  `post_status/4` posts the result of one Check on a commit as a Gitea commit status `conductor/<Check>`
  (conductor#54). The CI result that `pull_request/1` reads leaves those statuses out, so Conductor's own post never
  changes CIGreen.

  A Card's pull request is the one that Gitea links to the Card (`pull_request/1`, conductor#160).

  Every Gitea link that Conductor writes names the public url of Gitea, so the Owner opens it from any device
  (conductor#505). Each request names the public host, so Gitea writes the links of its answer with it
  (`Conductor.Adapters.GitHost.Gitea.Settings.public_host/0`). `card_link/1` and the address of a milestone also start
  with the public url.

  Config (`config :conductor, Conductor.Adapters.GitHost.Gitea`):

  - `url`: the address that Conductor calls.
  - `public_url`: the address that the Owner opens. With none, the links name `url`.
  - `org` and `project`: the organization and the Board.
  - `read_token`: the token of the reads, the label, the move, the add and the comment. It also writes the roadmap
    graph file and each dependency.
  - `merge_token`: the token of the merge. Only the reviewer and the Owner may merge.
  - `req_options`: config/test.exs routes each request to `Req.Test`, which replays the cassette of the test.
  - `page_size`: the size of a page of a Gitea list, 50 when it is not set.
  - `board_ids_secs`: how many seconds the Adapter keeps the ids of the Board, 600 when it is not set.
  - `archive_limit`: the most bytes that the files of one archive may hold, 100 MB when it is not set.
  """

  @behaviour Conductor.Adapters.GitHost

  import Conductor.Adapters.GitHost.Gitea.Settings,
    only: [setting: 1, page: 1, public_host: 0, path_part: 1]

  alias Conductor.Adapters.GitHost
  alias Conductor.Adapters.GitHost.Gitea.Actions
  alias Conductor.Adapters.GitHost.Gitea.BoardIds
  alias Conductor.Adapters.GitHost.Gitea.Workflows

  # The folder of the CI files of a repo (conductor#122).
  @workflows ".gitea/workflows"

  @limit 50

  # How long the Adapter keeps the ids of the Board, in seconds (conductor#123).
  @board_ids_secs 600

  # The most bytes that the files of one archive may hold in all, unpacked (conductor#198).
  @archive_limit 100_000_000

  # The context of each commit status that Conductor posts starts with it (conductor#54).
  @own_status "conductor/"

  # The target url of a commit status that a Gitea Actions job wrote: `/<org>/<repo>/actions/runs/<n>/jobs/<n>`.
  @actions_run ~r{/actions/runs/\d+/jobs/\d+\z}

  # The red CI results of a commit, as `Conductor.Core.Lifecycle.Checks.CIEnded` names them (conductor#544).
  @red_ci ~w(failure error)

  @impl true
  @doc "The column of the Board project that holds the Card, or `{:error, :not_in_project}`."
  @spec column(String.t()) :: {:ok, String.t()} | {:error, term()}
  def column(card) do
    on_board(fn board ->
      with {:ok, column, _issue} <- locate(board, card), do: {:ok, column["title"]}
    end)
  end

  @impl true
  @doc "The Cards in the column titled `title` of the Board project, as `<repo>#<number>`, in the column's order."
  @spec cards_in(String.t()) :: {:ok, [String.t()]} | {:error, term()}
  def cards_in(title) do
    org = setting(:org)

    with {:ok, issues} <- issues_in(title) do
      {:ok,
       for(
         %{"repository" => %{"full_name" => full_name}, "number" => number} <- issues,
         [^org, repo] <- [String.split(full_name, "/", parts: 2)],
         do: "#{repo}##{number}"
       )}
    end
  end

  @impl true
  @doc """
  The open Cards in the column titled `title` of the Board project, each with its title and the title of its milestone
  (nil for none), from the same one list of the column's issues (conductor#465). A closed issue goes.
  """
  @spec open_cards_in(String.t()) :: {:ok, [GitHost.board_card()]} | {:error, term()}
  def open_cards_in(title) do
    org = setting(:org)

    with {:ok, issues} <- issues_in(title) do
      {:ok,
       for(
         %{"repository" => %{"full_name" => full_name}, "state" => "open"} = issue <- issues,
         [^org, repo] <- [String.split(full_name, "/", parts: 2)],
         do: %{
           card: "#{repo}##{issue["number"]}",
           title: issue["title"],
           milestone: get_in(issue, ["milestone", "title"])
         }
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
  @doc """
  Removes the label named `label` from the Card's issue (conductor#83). Gitea removes a label of an issue by its id
  only, so it reads the issue's labels first: a Card with no such label sends no remove.
  """
  @spec remove_label(String.t(), String.t()) :: :ok | {:error, term()}
  def remove_label(card, label) do
    {repo, number} = parse(card)

    with {:ok, issue} <- issue(card) do
      case Enum.find(issue["labels"] || [], &(&1["name"] == label)) do
        nil -> :ok
        %{"id" => id} -> send_remove(repo, number, id)
      end
    end
  end

  defp send_remove(repo, number, id) do
    path = "/api/v1/repos/#{setting(:org)}/#{repo}/issues/#{number}/labels/#{id}"
    response = Req.delete!(req(:read_token), url: path)
    if response.status == 204, do: :ok, else: {:error, why(response)}
  end

  @impl true
  @doc """
  The address of the Card's issue page at the public url, such as
  `https://git.example.org/<org>/<repo>/issues/<n>` (conductor#505).
  """
  @spec card_link(String.t()) :: String.t()
  def card_link(card) do
    {repo, number} = parse(card)
    page("/#{setting(:org)}/#{repo}/issues/#{number}")
  end

  @impl true
  @doc """
  The text of the Card's issue, the names of its labels, the ids of its labels by name, the time of its newest edit,
  its state, and the id of its milestone (nil for none).
  """
  @spec card(String.t()) :: {:ok, Conductor.Adapters.GitHost.card_text()} | {:error, term()}
  def card(card) do
    with {:ok, issue} <- issue(card) do
      labels = issue["labels"] || []

      {:ok,
       %{
         body: issue["body"] || "",
         labels: Enum.map(labels, & &1["name"]),
         label_ids: Enum.group_by(labels, & &1["name"], & &1["id"]),
         updated_at: issue["updated_at"],
         state: issue["state"],
         milestone: get_in(issue, ["milestone", "id"])
       }}
    end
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
  The text of each comment on the Card's issue that the account of the read token wrote, oldest first (conductor#165).
  Conductor writes its comments with that token, so a comment of another account, such as an Engineer's, is not here.
  """
  @spec comments(String.t()) :: {:ok, [String.t()]} | {:error, term()}
  def comments(card) do
    {repo, number} = parse(card)

    with {:ok, %{"login" => login}} <- get("/api/v1/user", []),
         {:ok, comments} <- issue_comments(repo, number),
         do: {:ok, for(%{"user" => %{"login" => ^login}, "body" => body} <- comments, do: body)}
  end

  @impl true
  @doc """
  Each comment on the Card's issue, then each comment on its pull request numbered `number` (none for nil), oldest
  first, of any account (conductor#57). Gitea keeps the comments of a pull request as the comments of its issue.
  """
  @spec discussion(String.t(), pos_integer() | nil) ::
          {:ok, [Conductor.Adapters.GitHost.comment()]} | {:error, term()}
  def discussion(card, number) do
    {repo, issue} = parse(card)

    with {:ok, on_card} <- issue_comments(repo, issue, :card),
         {:ok, on_pull_request} <- pull_request_comments(repo, number),
         do: {:ok, on_card ++ on_pull_request}
  end

  defp pull_request_comments(_repo, nil), do: {:ok, []}
  defp pull_request_comments(repo, number), do: issue_comments(repo, number, :pull_request)

  # Each comment of the issue `number` of `repo` with its id, its text, its place `on` and the time of its last write.
  defp issue_comments(repo, number, on) do
    with {:ok, comments} <- issue_comments(repo, number),
         do:
           {:ok,
            for(
              %{"id" => id, "body" => body, "updated_at" => at} <- comments,
              do: %{id: id, body: body, on: on, written_at: at}
            )}
  end

  # Each comment of the issue `number` of `repo`, oldest first, as Gitea gives it: Gitea gives them all on one page.
  defp issue_comments(repo, number),
    do: get("/api/v1/repos/#{setting(:org)}/#{repo}/issues/#{number}/comments", [])

  @impl true
  @doc "The diff of pull request `number` of the Card's repo, as Gitea gives it (conductor#165)."
  @spec diff(String.t(), pos_integer()) :: {:ok, String.t()} | {:error, term()}
  def diff(card, number) do
    {repo, _number} = parse(card)
    get("/api/v1/repos/#{setting(:org)}/#{repo}/pulls/#{number}.diff", [])
  end

  @impl true
  @doc """
  Moves the Card into the column titled `title` of the Board project. It reads the Card's column first: it moves
  nothing for a Card in no column of the project, and sends no move for a Card in that column already.
  """
  @spec move(String.t(), String.t()) :: :ok | {:error, term()}
  def move(card, title), do: on_board(&move_on(&1, card, title))

  defp move_on(board, card, title) do
    with {:ok, to} <- column_titled(board, title),
         {:ok, from, issue} <- in_board(board, card) do
      if from["id"] == to["id"], do: :ok, else: send_move(board, issue, to)
    end
  end

  @impl true
  @doc """
  Adds the Card, which is in no column of the Board project, to the column titled `title`. It reads the Card's column
  first: it sends no add for a Card in that column already, and refuses a Card in another column with
  `{:error, {:on_board, column}}` (`move/2` moves that Card). It finds the column by its title, never by its id.

  It never takes a Card from another project of the organization, such as a Card of another board: Gitea's read of
  the issue names its projects, and a Card in another project gives `{:error, {:other_project, title}}`
  (conductor#49), with no add.
  """
  @spec add(String.t(), String.t()) :: :ok | {:error, term()}
  def add(card, title), do: on_board(&add_on(&1, card, title))

  defp add_on(board, card, title) do
    with {:ok, %{"id" => to_id} = to} <- column_titled(board, title) do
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
    with {:ok, issue} <- issue(card),
         :ok <- in_no_project(issue) do
      response = Req.post!(req(:read_token), url: "#{issues_path(board, to)}/#{issue["id"]}")
      if response.status == 201, do: :ok, else: {:error, why(response)}
    end
  end

  defp in_no_project(%{"projects" => [%{"title" => title} | _]}),
    do: {:error, {:other_project, title}}

  defp in_no_project(_issue), do: :ok

  defp send_move(board, issue, to) do
    path = "#{board.path}/issues/#{issue["id"]}/move"
    response = Req.post!(req(:read_token), url: path, json: %{column_id: to["id"]})
    if response.status == 204, do: :ok, else: {:error, why(response)}
  end

  @impl true
  @doc """
  The open issues of the milestone titled `milestone` of `repo`, not its pull requests, as `<repo>#<number>` with their
  titles, page by page: Gitea's `milestones` filter (conductor#302).
  """
  @spec open_cards(String.t(), String.t()) ::
          {:ok, [Conductor.Adapters.GitHost.titled()]} | {:error, term()}
  def open_cards(repo, milestone), do: read_open_cards(repo, milestones: milestone)

  @impl true
  @doc """
  Every issue of each milestone titled `milestone`, in any repo of the org, open and closed, as `<repo>#<number>` with
  its title and whether it is open: one search of the org's issues with Gitea's `milestones` filter and the state `all`
  (conductor#476, conductor#483). Gitea drops the filter for a title that no milestone holds, and then gives every
  issue: so the Adapter keeps only the issues of the org whose milestone has the title.
  """
  @spec milestone_cards(String.t()) ::
          {:ok, [Conductor.Adapters.GitHost.member()]} | {:error, term()}
  def milestone_cards(milestone) do
    org = setting(:org)

    with {:ok, issues} <-
           all("/api/v1/repos/issues/search",
             owner: org,
             state: "all",
             type: "issues",
             milestones: milestone
           ),
         do:
           {:ok,
            for(
              %{"repository" => %{"full_name" => full_name}} = issue <- issues,
              get_in(issue, ["milestone", "title"]) == milestone,
              [^org, repo] <- [String.split(full_name, "/", parts: 2)],
              do: %{
                card: "#{repo}##{issue["number"]}",
                title: issue["title"],
                open: issue["state"] == "open"
              }
            )}
  end

  defp read_open_cards(repo, filter) do
    with {:ok, issues} <-
           all(
             "/api/v1/repos/#{setting(:org)}/#{repo}/issues",
             [state: "open", type: "issues"] ++ filter
           ),
         do: {:ok, Enum.map(issues, &%{card: "#{repo}##{&1["number"]}", title: &1["title"]})}
  end

  @impl true
  @doc """
  The milestone that `title` names of `repo`, with its id, its description, its state, the address of its page and
  the count of its open and its closed issues (conductor#302, conductor#425). Gitea finds a milestone by its id, and
  else by its title.
  """
  @spec milestone(String.t(), String.t()) ::
          {:ok, Conductor.Adapters.GitHost.milestone()} | {:error, term()}
  def milestone(repo, title) do
    name = path_part(title)

    with {:ok, found} <- get("/api/v1/repos/#{setting(:org)}/#{repo}/milestones/#{name}", []),
         do:
           {:ok,
            %{
              id: found["id"],
              title: found["title"],
              description: found["description"] || "",
              state: found["state"],
              url: page("/#{setting(:org)}/#{repo}/milestone/#{found["id"]}"),
              open: found["open_issues"],
              closed: found["closed_issues"]
            }}
  end

  @impl true
  @doc """
  Each milestone, open and closed, of each repo of the org that keeps issues (conductor#485, conductor#499): one list
  of the org's repos, then one list of the milestones of each repo in every state, page by page.
  """
  @spec milestones() ::
          {:ok, [Conductor.Adapters.GitHost.repo_milestone()]} | {:error, term()}
  def milestones do
    org = setting(:org)

    with {:ok, repos} <- all("/api/v1/orgs/#{org}/repos") do
      repos
      |> Enum.filter(&(&1["has_issues"] != false))
      |> Enum.reduce_while({:ok, []}, &with_milestones(org, &1, &2))
    end
  end

  # The milestones read so far, with those of `repo`; the first failed read stops the reads.
  defp with_milestones(org, %{"name" => repo}, {:ok, found}) do
    case milestones_of(org, repo) do
      {:ok, milestones} -> {:cont, {:ok, found ++ milestones}}
      error -> {:halt, error}
    end
  end

  defp milestones_of(org, repo) do
    with {:ok, milestones} <- all("/api/v1/repos/#{org}/#{repo}/milestones", state: "all"),
         do: {:ok, Enum.map(milestones, &repo_milestone(org, repo, &1))}
  end

  defp repo_milestone(org, repo, m),
    do: %{
      repo: repo,
      id: m["id"],
      title: m["title"],
      url: page("/#{org}/#{repo}/milestone/#{m["id"]}"),
      open: m["open_issues"],
      closed: m["closed_issues"],
      state: m["state"],
      closed_at: closed_at(m)
    }

  # The time of the close of a milestone that Gitea gives: nil while it is open (conductor#499).
  defp closed_at(%{"state" => "closed", "closed_at" => at}) when is_binary(at), do: at

  defp closed_at(_open), do: nil

  @impl true
  @doc "Closes the milestone of `repo` with the id `id`: Gitea's edit of a milestone (conductor#425)."
  @spec close_milestone(String.t(), pos_integer()) :: :ok | {:error, term()}
  def close_milestone(repo, id) do
    path = "/api/v1/repos/#{setting(:org)}/#{repo}/milestones/#{id}"
    response = Req.patch!(req(:read_token), url: path, json: %{state: "closed"})
    if response.status == 200, do: :ok, else: {:error, why(response)}
  end

  @impl true
  @doc """
  The issues that the Card's issue depends on, open or closed, each with the title of its milestone (nil for none,
  conductor#476). A blocker of the org is `<repo>#<number>`; a blocker of another org keeps its org,
  `<org>/<repo>#<number>`.
  """
  @spec blockers(String.t()) :: {:ok, [Conductor.Adapters.GitHost.blocker()]} | {:error, term()}
  def blockers(card) do
    {repo, number} = parse(card)
    org = setting(:org)

    with {:ok, issues} <- all("/api/v1/repos/#{org}/#{repo}/issues/#{number}/dependencies") do
      {:ok,
       for issue <- issues do
         name = String.trim_leading(issue["repository"]["full_name"], "#{org}/")

         %{
           card: "#{name}##{issue["number"]}",
           title: issue["title"],
           open: issue["state"] == "open",
           milestone: get_in(issue, ["milestone", "title"])
         }
       end}
    end
  end

  @impl true
  @doc """
  Makes the Card's issue depend on the issue of `blocker` (conductor#338): `POST` of the blocker's owner, repo and
  number to the Card's dependencies. Gitea answers HTTP 500 for a dependency that exists already (harness#382), so a
  refused write reads the dependencies again, and gives `:ok` when the Card waits on `blocker`.
  """
  @spec link_blocker(String.t(), String.t()) :: :ok | {:error, term()}
  def link_blocker(card, blocker), do: write_dependency(card, blocker, :post, true)

  @impl true
  @doc """
  Ends the dependency of the Card's issue on the issue of `blocker` (conductor#338): `DELETE` with the same body. A
  refused write reads the dependencies again, and gives `:ok` when the Card no longer waits on `blocker`, so an unlink
  of a pair that is not linked succeeds.
  """
  @spec unlink_blocker(String.t(), String.t()) :: :ok | {:error, term()}
  def unlink_blocker(card, blocker), do: write_dependency(card, blocker, :delete, false)

  defp write_dependency(card, blocker, method, linked?) do
    {repo, number} = parse(card)
    path = "/api/v1/repos/#{setting(:org)}/#{repo}/issues/#{number}/dependencies"

    response =
      Req.request!(req(:read_token), method: method, url: path, json: issue_meta(blocker))

    if response.status in [200, 201],
      do: :ok,
      else: ensure_linked(card, blocker, linked?, why(response))
  end

  # The end state that the write wanted holds: `:ok`. Else the write's own error stands, also when the read fails.
  defp ensure_linked(card, blocker, linked?, error) do
    case blockers(card) do
      {:ok, blockers} ->
        if Enum.any?(blockers, &(&1.card == blocker)) == linked?, do: :ok, else: {:error, error}

      {:error, _read} ->
        {:error, error}
    end
  end

  # The issue of a Card, as Gitea names an issue in a dependency: a Card of another org keeps its org,
  # `<org>/<repo>#<number>`, as `blockers/1` names it.
  defp issue_meta(blocker) do
    {name, index} = parse(blocker)

    {owner, repo} =
      case String.split(name, "/", parts: 2) do
        [owner, repo] -> {owner, repo}
        [repo] -> {setting(:org), repo}
      end

    %{owner: owner, repo: repo, index: index}
  end

  @impl true
  @doc """
  The Board column of the Card, nil for none, and the time it entered that column (conductor#122): the newest
  `project_board` item of its timeline, which Gitea writes when it adds an issue to a column or moves it. A Card of
  another org, `<org>/<repo>#<number>`, gives nil for both, with no call. Its spec is the callback's.
  """
  def column_since(card) do
    if String.contains?(card, "/"),
      do: {:ok, %{column: nil, since: nil}},
      else: read_column_since(card)
  end

  defp read_column_since(card) do
    with {:ok, column} <- column_or_nil(card),
         {:ok, items} <- timeline(card) do
      moves = for %{"type" => "project_board", "created_at" => at} <- items, do: at
      {:ok, %{column: column, since: if(column, do: Enum.at(moves, -1))}}
    end
  end

  # The mark of the TechLead or of an Engineer, at the start or the end of a text (conductor#596).
  @writer_mark ~r/\A\s*<!-- from=(?:tech-lead|engineer)\b[^>]*-->|<!-- from=(?:tech-lead|engineer)\b[^>]*-->\s*\z/

  @impl true
  @doc """
  The Card bodies and the comments that the TechLead or an Engineer wrote from `from` to `to` (conductor#596). Its spec
  is the callback's. One search gives the org's Cards that Gitea updated from `from` on. One list of the comments of
  each repo that keeps issues gives those updated from `from` on, on Cards and on pull requests. All sessions write with
  one account, so only the writer mark names the writer.

  A text counts at its `created_at`, which no later edit changes. So a move or a comment on an old Card does not count
  the body of that Card again.
  """
  def texts(from, to) do
    org = setting(:org)
    since = DateTime.to_iso8601(from)

    with {:ok, cards} <-
           all("/api/v1/repos/issues/search",
             owner: org,
             state: "all",
             type: "issues",
             since: since
           ),
         {:ok, repos} <- all("/api/v1/orgs/#{org}/repos"),
         {:ok, comments} <-
           repos
           |> Enum.filter(&(&1["has_issues"] != false))
           |> GitHost.read_each(
             &all("/api/v1/repos/#{org}/#{&1["name"]}/issues/comments", since: since)
           ) do
      period = DateTime.to_unix(from)..(DateTime.to_unix(to) - 1)//1
      {:ok, Enum.flat_map(cards ++ Enum.concat(comments), &written(&1, period))}
    end
  end

  # The text of `item`, a Card or a comment, without its writer mark, as a list of one; none for a text of no session or
  # of another period.
  defp written(%{"created_at" => created_at, "body" => body}, period) do
    at = unix(created_at)

    if at in period and (body || "") =~ @writer_mark,
      do: [%{at: at, text: body |> String.replace(@writer_mark, "") |> String.trim()}],
      else: []
  end

  @impl true
  @doc """
  Each merged pull request of the org that Gitea updated from `since` on, with its Card, Gitea's `merged_at` and its
  merge commit (conductor#581). One search of the org's closed pull requests updated since `since`, as
  `milestone_cards/1` searches, keeps each merged one whose body names a Card on its first line. Then one read of each
  kept pull request gives its `merge_commit_sha`. One read of the statuses of its head gives `green_at`, the time its
  CI turned green, as `pull_request/1` gives it (conductor#537). It reads at most 8 merges at the same time, and gives
  them in the order of the search; one failed read fails the whole read (`GitHost.read_each/2`, conductor#722). One
  more search of the org's Cards updated since `since` gives the `labels` of each merged Card. A merge closes its Card,
  so the Card changed after `since` too. The search filters no label, because Gitea ignores a label name that it does
  not hold. The Sensor applies the one rule of the Irreversible label
  (`Conductor.Core.Facts.Card.irreversible?/1`). Its spec is the callback's.

  The Card comes from the first line of the body. `Closes #<n>` names an issue of the pull request's own repo, the form
  that links it in Gitea. `Closes <org>/<repo>#<n>` names an issue of any repo: a Card of the org is `<repo>#<n>`, and
  a Card of another org keeps its org, `<org>/<repo>#<n>`.
  """
  def merged_since(since) do
    org = setting(:org)

    with {:ok, pulls} <-
           all("/api/v1/repos/issues/search",
             owner: org,
             state: "closed",
             type: "pulls",
             since: since
           ),
         {:ok, labels} <- card_labels(org, since) do
      pulls
      |> Enum.flat_map(&merge_of(&1, org))
      |> Enum.map(&Map.put(&1, :labels, labels[&1.card]))
      |> GitHost.read_each(&with_merge_commit(org, &1))
    end
  end

  # The names of the labels of each Card of the org that Gitea updated from `since` on, open or closed, by Card.
  defp card_labels(org, since) do
    with {:ok, issues} <-
           all("/api/v1/repos/issues/search",
             owner: org,
             state: "all",
             type: "issues",
             since: since
           ) do
      {:ok,
       for(
         %{"number" => number, "repository" => %{"full_name" => full_name}} = issue <- issues,
         [^org, repo] <- [String.split(full_name, "/", parts: 2)],
         into: %{},
         do: {"#{repo}##{number}", for(%{"name" => name} <- issue["labels"] || [], do: name)}
       )}
    end
  end

  # The merge of `pull`, one item of the search, as a list of one; none when the pull request is of another org, is not
  # merged, or names no Card on the first line of its body.
  defp merge_of(pull, org) do
    with %{"repository" => %{"full_name" => full_name}, "number" => number} <- pull,
         [^org, repo] <- String.split(full_name, "/", parts: 2),
         %{"merged" => true, "merged_at" => merged_at} when is_binary(merged_at) <-
           pull["pull_request"],
         card when is_binary(card) <- closed_card(pull["body"] || "", org, repo) do
      [%{card: card, merged_at: merged_at, repo: repo, number: number}]
    else
      _other -> []
    end
  end

  # The Card that the first line of a body closes: `Closes #<n>` or `Closes <org>/<repo>#<n>`, in any case; nil for a
  # first line that names none.
  defp closed_card(body, org, repo) do
    with [word, ref | _rest] <- body |> String.split("\n", parts: 2) |> hd() |> String.split(),
         "closes" <- String.downcase(word),
         [owner_repo, digits] <- String.split(ref, "#", parts: 2),
         [number | _rest] when number != "" <- String.split(digits, ~r/\D/, parts: 2) do
      card_of(String.split(owner_repo, "/"), number, org, repo)
    else
      _other -> nil
    end
  end

  # The Card of issue `number` of the repo that a `Closes` line names: the pull request's own repo, a repo of the org,
  # or a repo of another org.
  defp card_of([""], number, _org, repo), do: "#{repo}##{number}"
  defp card_of([org, other], number, org, _repo), do: "#{other}##{number}"
  defp card_of([owner, other], number, _org, _repo), do: "#{owner}/#{other}##{number}"
  defp card_of(_names, _number, _org, _repo), do: nil

  # `merge` with the commit that its merge made on master, and the time its CI turned green on its head (conductor#537).
  defp with_merge_commit(org, merge) do
    with {:ok, pull} <- get("/api/v1/repos/#{org}/#{merge.repo}/pulls/#{merge.number}", []),
         {:ok, statuses} <- commit_statuses(merge.repo, get_in(pull, ["head", "sha"])) do
      {:ok,
       %{
         card: merge.card,
         merged_at: merge.merged_at,
         merge_commit: merge_commit(pull),
         green_at: green_at(statuses),
         labels: merge.labels
       }}
    end
  end

  # Every item of the timeline of the Card's issue.
  defp timeline(card) do
    {repo, number} = parse(card)
    all("/api/v1/repos/#{setting(:org)}/#{repo}/issues/#{number}/timeline")
  end

  defp column_or_nil(card) do
    case column(card) do
      {:error, :not_in_project} -> {:ok, nil}
      read -> read
    end
  end

  @impl true
  @doc """
  The checks that the commit or branch `ref` of `repo` requires of a pull request that changes `files`
  (conductor#122): for each CI file of `.gitea/workflows/` at `ref`, the status name of each job that runs on that pull
  request (`Conductor.Adapters.GitHost.Gitea.Workflows`, conductor#449). A repo with no such folder gives none. Its spec
  is the callback's.
  """
  def required_checks(repo, ref, files),
    do: jobs_of_workflows(repo, ref, &Workflows.required(&1, &2, files))

  # The jobs that `names` gives for the path and the text of each CI file at `ref`.
  defp jobs_of_workflows(repo, ref, names) do
    with {:ok, entries} <- contents(repo, ref, @workflows) do
      (entries || [])
      |> Enum.filter(&workflow_file?/1)
      |> Enum.reduce_while({:ok, []}, &add_jobs(repo, ref, names, &1, &2))
    end
  end

  defp workflow_file?(%{"type" => "file", "name" => name}),
    do: String.ends_with?(name, [".yml", ".yaml"])

  defp workflow_file?(_entry), do: false

  defp add_jobs(repo, ref, names_of, %{"path" => path}, {:ok, names}) do
    case contents(repo, ref, path) do
      {:ok, %{"content" => content}} ->
        {:cont, {:ok, names ++ names_of.(path, decode(content))}}

      {:ok, nil} ->
        {:cont, {:ok, names}}

      error ->
        {:halt, error}
    end
  end

  @impl true
  @doc """
  The files of `ref`, a commit or a branch, of `repo` (conductor#198), from one read of Gitea's gzipped tar archive of
  it: each `{path, text}`, with the path from the root of the repo. Gitea puts each path under `<repo>/`, which this
  read takes off. Its spec is the callback's.

  It reads the size of each file from the archive's table first, and unpacks nothing when the files hold more than
  `archive_limit` bytes in all (100 MB when it is not set): `{:error, {:archive, {:too_big, bytes}}}`.
  """
  def archive(repo, ref) do
    path = "/api/v1/repos/#{setting(:org)}/#{repo}/archive/#{ref}.tar.gz"
    response = Req.get!(req(:read_token), url: path, decode_body: false)

    case response.status do
      200 -> unpack({:binary, response.body})
      _other -> {:error, why(response)}
    end
  end

  # The files of the gzipped tar `tar`, each with its path from the root of the repo. The archive is unpacked in memory
  # only after its table shows that its files fit in `archive_limit`, so Sobelow's finding of a tar that exhausts
  # memory does not apply.
  # sobelow_skip ["DOS.Tar"]
  defp unpack(tar) do
    with {:ok, table} <- :erl_tar.table(tar, [:compressed, :verbose]),
         :ok <- fits(table),
         {:ok, entries} <- :erl_tar.extract(tar, [:compressed, :memory]) do
      {:ok, for({name, text} <- entries, do: {name |> to_string() |> unroot(), text})}
    else
      {:error, reason} -> {:error, {:archive, reason}}
    end
  end

  # :ok when the files of the archive's table hold no more than the limit in all.
  defp fits(table) do
    bytes = table |> Enum.map(&elem(&1, 2)) |> Enum.sum()

    if bytes <= (setting(:archive_limit) || @archive_limit),
      do: :ok,
      else: {:error, {:too_big, bytes}}
  end

  # The path of an archive entry with its first segment, the `<repo>/` folder, taken off.
  defp unroot(name), do: name |> String.split("/", parts: 2) |> Enum.at(-1)

  @impl true
  @doc """
  The file at `path` on `branch` of `repo`, a branch or a commit (conductor#201): its text and the commit that last
  changed it; `\"\"` and nil for none.
  """
  @spec file(String.t(), String.t(), String.t()) ::
          {:ok, Conductor.Adapters.GitHost.file()} | {:error, term()}
  def file(repo, branch, path) do
    case contents(repo, branch, path) do
      {:ok, nil} -> {:ok, %{text: "", commit: nil}}
      {:ok, file} -> {:ok, %{text: decode(file["content"]), commit: file["last_commit_sha"]}}
      error -> error
    end
  end

  @impl true
  @doc """
  Writes `text` to the file at `path` on `branch` of `repo`, in one commit with the message `message`, with no pull
  request. When the branch lacks the file, the branch may be missing too: Gitea makes it from master (a 409 means it
  exists), and the write reads the file again, since master may hold it. Its spec is the callback's.
  """
  def write_file(repo, branch, path, text, message) do
    write = %{repo: repo, branch: branch, path: path, text: text, message: message}

    case contents(repo, branch, path) do
      {:ok, nil} ->
        with :ok <- new_branch(repo, branch),
             {:ok, file} <- contents(repo, branch, path),
             do: put_file(write, file)

      {:ok, file} ->
        put_file(write, file)

      error ->
        error
    end
  end

  defp new_branch(repo, branch) do
    response =
      Req.post!(req(:read_token),
        url: "/api/v1/repos/#{setting(:org)}/#{repo}/branches",
        json: %{new_branch_name: branch, old_ref_name: "master"}
      )

    if response.status in [201, 409], do: :ok, else: {:error, why(response)}
  end

  # Gitea creates a new file with POST and changes a file with PUT, which names the blob it changes.
  defp put_file(%{repo: repo, path: path} = write, file) do
    json = %{content: Base.encode64(write.text), message: write.message, branch: write.branch}
    url = "/api/v1/repos/#{setting(:org)}/#{repo}/contents/#{path}"

    response =
      case file do
        nil -> Req.post!(req(:read_token), url: url, json: json)
        %{"sha" => sha} -> Req.put!(req(:read_token), url: url, json: Map.put(json, :sha, sha))
      end

    if response.status in [200, 201], do: :ok, else: {:error, why(response)}
  end

  # The file at `path` on `branch` as Gitea's contents read gives it, or nil when the branch or the file is missing.
  defp contents(repo, branch, path) do
    case get("/api/v1/repos/#{setting(:org)}/#{repo}/contents/#{path}", ref: branch) do
      {:error, "Gitea answered 404" <> _} -> {:ok, nil}
      read -> read
    end
  end

  # Gitea gives a file's text in base64, with a line end after each 60 signs.
  defp decode(content), do: content |> String.replace(~r/\s/, "") |> Base.decode64!()

  # The answer of `fun` for the Board, with its kept ids, or with the ids of a new search when none are kept.
  defp on_board(fun) do
    case BoardIds.kept(projects_path(), setting(:project), board_ids_secs()) do
      nil -> with {:ok, board} <- find_board(), do: on_found(board, fun)
      kept -> kept |> fun.() |> checked(kept, fun)
    end
  end

  defp on_found(board, fun) do
    :ok = BoardIds.keep(projects_path(), setting(:project), board)
    fun.(board)
  end

  # `answer`, which `fun` gave for the kept Board `kept`. When it can come from wrong ids, one new search checks them:
  # on another Board than the kept one, `fun` runs once more. A failed search gives its error.
  defp checked(answer, kept, fun) do
    if wrong_ids?(answer) do
      case find_board() do
        {:ok, ^kept} -> answer
        {:ok, board} -> on_found(board, fun)
        error -> error
      end
    else
      answer
    end
  end

  # Whether the answer can come from ids that the Board no longer has, or from a column that the Owner made later.
  defp wrong_ids?({:error, "Gitea answered 404" <> _}), do: true
  defp wrong_ids?({:error, :not_in_project}), do: true

  defp wrong_ids?({:error, {reason, _name}}),
    do: reason in [:no_column, :not_in_project, :other_project]

  defp wrong_ids?(_answer), do: false

  defp board_ids_secs, do: setting(:board_ids_secs) || @board_ids_secs

  defp projects_path, do: "/api/v1/orgs/#{setting(:org)}/projects"

  # The Board project, from a search of Gitea: the path of its API, and the id and the title of each of its columns, in
  # the Board's order.
  defp find_board do
    with {:ok, project} <- project(projects_path()),
         path = "#{projects_path()}/#{project}",
         {:ok, columns} <- get("#{path}/columns", limit: @limit) do
      columns = Enum.sort_by(columns, &{&1["sorting"], &1["id"]})
      {:ok, %{path: path, columns: Enum.map(columns, &Map.take(&1, ["id", "title"]))}}
    end
  end

  # Every issue of the column titled `title`.
  defp issues_in(title) do
    on_board(fn board ->
      with {:ok, column} <- column_titled(board, title), do: all(issues_path(board, column))
    end)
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
  The pull request of the Card, by Gitea's own link (docs/decisions/20261204203810-pull-request-link-from-gitea.md):
  a `pull_ref` item of the Card's timeline, from the Card's repo, that Gitea set to `closes`. Gitea sets it when a
  pull request names the Card with a close keyword, and sets it to `neutered` when an edit removes the keyword; a merge
  closes only the Cards that Gitea links so. Conductor keeps no rule of its own. The open pull request comes first,
  then the merged one, and of two the one with the highest number; a closed pull request that is not merged does not
  count. It has the CI
  result of its newest commit.

  With no link, an open pull request on the Card's branch (`*/<n>-*` or `<n>-*`, ADR 0015) is `unlinked`: the Card has
  no pull request (`number` nil), and `unlinked` names the one that Gitea does not link, nil for none.

  `timeline` holds the comments, the moves and the label changes of the Card, from the same read of its timeline
  (conductor#740, conductor#759). Gitea writes a `project_board` item at each move into a column, and a `project` item
  when an issue enters or leaves a project. Neither names the column. It writes a `label` item when a label comes, with
  the body "1", and when a label goes, with an empty body. The item gives the label its name of today.

  The CI result counts only the statuses that a Gitea Actions job wrote (conductor#103), and never a status that
  Conductor posted, whose context starts with `conductor/` (conductor#54). A status that a person or a
  script wrote, such as the `hold` of the old harness, does not change it. A cancelled run is no result, not red CI
  (conductor#108): when each red job of the commit was cancelled, and another job of the commit is pending, the CI
  result is `pending`. While the result is `success`, `green_at` is the newest time that Gitea stamped on those
  statuses (conductor#537).

  While the result is red, `failure` or `error`, `failed` names each commit of the pull request whose CI result is red,
  oldest first (conductor#544): one more read of the commits of the pull request, page by page, and one read of the
  statuses of each commit but the newest. While the result is any other, `failed` is nil, with no call.
  """
  @spec pull_request(String.t()) ::
          {:ok, Conductor.Adapters.GitHost.pull_request()} | {:error, term()}
  def pull_request(card) do
    with {:ok, items} <- timeline(card),
         {:ok, pull} <- linked_pull(card, items),
         {:ok, read} <- if(pull, do: with_push(card, pull), else: unlinked(card)),
         do: {:ok, Map.put(read, :timeline, history(items))}
  end

  # The comments, the moves and the label changes of a timeline, oldest first (`GitHost.pull_request/1`).
  defp history(items) do
    items
    |> Enum.filter(&history_item?/1)
    |> Enum.map(&history_item(&1["type"], &1["user"]["login"], &1))
  end

  defp history_item?(%{"type" => type}), do: type in ~w(comment project project_board label)

  defp history_item("label", login, item), do: %{by: login, label: item["label"]["name"]}
  defp history_item("comment", login, item), do: %{by: login, comment: item["body"]}
  defp history_item(_move, login, _item), do: %{by: login, comment: nil}

  defp with_ci(card, pull) do
    {repo, _number} = parse(card)
    sha = pull["head"]["sha"]

    with {:ok, status} <-
           get("/api/v1/repos/#{setting(:org)}/#{repo}/commits/#{sha}/status", []),
         {:ok, behind} <- behind(repo, pull) do
      statuses = status["statuses"] || []

      {:ok,
       %{
         number: pull["number"],
         head: sha,
         ci: ci(statuses),
         green_at: green_at(statuses),
         merged: pull["merged"] == true,
         unlinked: nil,
         behind: behind,
         title: pull["title"],
         mergeable: pull["mergeable"],
         ci_commit: status["sha"] || sha,
         base: get_in(pull, ["base", "sha"]),
         reported: reported(statuses),
         red_jobs: red_jobs(statuses),
         running: running(statuses),
         ended: ended(statuses),
         merge_commit: merge_commit(pull)
       }}
    end
  end

  # The commits of the pull request whose CI failed, oldest first, while CI failed on its newest commit (conductor#544).
  # Gitea's order of the list does not count: the line of the pull request runs from its newest commit through the first
  # parent of each commit, so a merge of master into the branch keeps the commits of the branch, and the commits of
  # master stay out, as Gitea lists none of them. nil with no call while CI on the newest commit did not fail.
  defp failed(repo, %{"number" => number, "head" => %{"sha" => head}}, ci) when ci in @red_ci do
    with {:ok, commits} <-
           all("/api/v1/repos/#{setting(:org)}/#{repo}/pulls/#{number}/commits",
             verification: false,
             files: false
           ),
         do: red_commits(repo, older(head, Map.new(commits, &{&1["sha"], &1})), [head])
  end

  defp failed(_repo, _pull, _ci), do: {:ok, nil}

  # The commits of the line of the pull request before `sha`, newest first: the first parent of each commit, while
  # `by_sha`, the commits that Gitea lists, holds it.
  defp older(sha, by_sha) do
    case by_sha |> get_in([sha, "parents"]) |> parent(by_sha) do
      nil -> []
      parent -> [parent | older(parent, by_sha)]
    end
  end

  # The first parent, when Gitea lists it as a commit of the pull request; nil otherwise.
  defp parent([%{"sha" => sha} | _rest], by_sha) when is_map_key(by_sha, sha), do: sha
  defp parent(_parents, _by_sha), do: nil

  # The red commits, oldest first: `older`, newest first, whose CI result is red (`@red_ci`), before `red`.
  defp red_commits(_repo, [], red), do: {:ok, red}

  defp red_commits(repo, [sha | older], red) do
    with {:ok, statuses} <- commit_statuses(repo, sha) do
      red = if ci(statuses) in @red_ci, do: [sha | red], else: red
      red_commits(repo, older, red)
    end
  end

  # The pull request with its CI result (`with_ci/2`), `pushed_at`, the time Gitea saw its newest push (conductor#533),
  # and `failed`, its commits whose CI failed (conductor#544).
  defp with_push(card, pull) do
    {repo, _number} = parse(card)

    with {:ok, read} <- with_ci(card, pull),
         {:ok, pushed_at} <- pushed_at(repo, pull),
         {:ok, failed} <- failed(repo, pull, read.ci),
         do: {:ok, Map.merge(read, %{pushed_at: pushed_at, failed: failed})}
  end

  # The time Gitea saw the newest push to an open pull request, in Unix seconds (conductor#533): the newest `pull_push`
  # item of its timeline. Gitea writes that item at each push after the open. It writes none for the commits that open
  # the pull request, so with no item the time is the open of the pull request. A merged or closed pull request waits
  # on no CI: nil, with no call.
  defp pushed_at(repo, %{"state" => "open", "merged" => merged} = pull) when merged != true do
    with {:ok, items} <-
           all("/api/v1/repos/#{setting(:org)}/#{repo}/issues/#{pull["number"]}/timeline") do
      pushes = for %{"type" => "pull_push", "created_at" => at} <- items, do: at
      {:ok, unix(Enum.at(pushes, -1) || pull["created_at"])}
    end
  end

  defp pushed_at(_repo, _pull), do: {:ok, nil}

  # The Unix seconds of a time that Gitea writes as RFC 3339, such as `2026-12-02T00:06:36Z`. nil for none, and nil for
  # a malformed time: the Card then gets no "No CI started" text, and the read of the pull request does not fail.
  defp unix(at) when is_binary(at) do
    :calendar.rfc3339_to_system_time(String.to_charlist(at), unit: :second)
  catch
    # Erlang's parser raises a match or function clause error on a malformed time.
    :error, _malformed -> nil
  end

  defp unix(_at), do: nil

  # The commit that the merge made on master (conductor#514); nil before the merge. Gitea answers it as
  # `merge_commit_sha`.
  defp merge_commit(%{"merged" => true, "merge_commit_sha" => sha}) when is_binary(sha), do: sha
  defp merge_commit(_pull), do: nil

  @impl true
  @doc """
  The statuses on the merge commit `commit` of the Card's repo, but those that Conductor posted (conductor#514): each
  status of a CI job of master, and each status that a script posts, such as the smoke test that `dendral infra apply`
  posts. Gitea cancels the CI run of a commit of master at a newer commit, so a cancelled job has no result: the combined
  state is `pending`, also when each other status passed, and `failure` when another status is red (conductor#777). With
  no cancelled job, the state counts the statuses as `ci/1` counts the jobs of a pull request. `failed` names each red
  status by its context, but a cancelled job. `jobs` gives the result of each Gitea Actions job that ended, by its
  context (conductor#671).
  """
  @spec merge_statuses(String.t(), String.t()) ::
          {:ok, Conductor.Adapters.GitHost.merge_statuses()} | {:error, term()}
  def merge_statuses(card, commit) do
    {repo, _number} = parse(card)

    with {:ok, statuses} <- commit_statuses(repo, commit) do
      {cancelled, ended} =
        statuses |> Enum.reject(&own?/1) |> Enum.split_with(&(red?(&1) and cancelled?(&1)))

      {:ok,
       %{
         ci: merge_ci(combined(ended), cancelled),
         failed: red_names(ended),
         jobs: results(ended)
       }}
    end
  end

  defp red_names(statuses),
    do: for(%{"context" => name} = red <- statuses, red?(red), uniq: true, do: name)

  # The combined state of a merge commit, from the state of its other statuses and its cancelled jobs `cancelled`.
  defp merge_ci("failure", _cancelled), do: "failure"
  defp merge_ci(_state, [_job | _more]), do: "pending"
  defp merge_ci(state, []), do: state

  # The result of each Gitea Actions job of `statuses` that ended, by its context: none for a job that is pending or
  # that was cancelled.
  defp results(statuses) do
    for %{"context" => name} = status <- jobs(statuses),
        result = result(status),
        into: %{},
        do: {name, result}
  end

  defp result(status) do
    cond do
      passed?(status) -> :passed
      red?(status) and not cancelled?(status) -> :failed
      true -> nil
    end
  end

  # Each status on the commit `commit` of `repo`, of any account.
  defp commit_statuses(repo, commit) do
    with {:ok, status} <-
           get("/api/v1/repos/#{setting(:org)}/#{repo}/commits/#{commit}/status", []),
         do: {:ok, status["statuses"] || []}
  end

  @impl true
  @doc """
  The log of each CI job that failed on the commit `commit` of the Card's repo (conductor#341): each red status of a
  Gitea Actions job, as `ci/1` counts it, but a cancelled one, by its context. `job_log/2` reads each log. Stops at the
  first read that fails.
  """
  @spec failed_job_logs(String.t(), String.t()) ::
          {:ok, [Conductor.Adapters.GitHost.job_log()]} | {:error, term()}
  def failed_job_logs(card, commit) do
    {repo, _number} = parse(card)

    with {:ok, statuses} <- commit_statuses(repo, commit),
         do: statuses |> red_jobs() |> job_logs(card, [])
  end

  # The red Gitea Actions jobs of `statuses`, but a cancelled one: the context and the link of each status.
  defp red_jobs(statuses) do
    for %{"context" => name, "target_url" => url} = status <- jobs(statuses),
        red?(status),
        not cancelled?(status),
        do: %{name: name, address: url}
  end

  # The log of each job of `jobs`, in order; the first read that fails stops the reads.
  defp job_logs([], _card, logs), do: {:ok, Enum.reverse(logs)}

  defp job_logs([%{name: name} = job | rest], card, logs) do
    with {:ok, log} <- job_log(card, job),
         do: job_logs(rest, card, [%{name: name, log: log} | logs])
  end

  @impl true
  @doc """
  The log of the red CI job `job` of the Card's repo (conductor#341, conductor#737). Its address names the run and the
  job by their ids, `/<org>/<repo>/actions/runs/<run>/jobs/<job>`, as `actions_job?/1` checked. The read lists the jobs
  of the run (`/actions/runs/<run>/jobs`), so a job that the run does not hold is an error, then reads the text of the
  job's log (`/actions/jobs/<job>/logs`) with the read token. A read that gets no answer is an error too.
  """
  @spec job_log(String.t(), Conductor.Adapters.GitHost.red_job()) ::
          {:ok, String.t()} | {:error, term()}
  def job_log(card, %{address: address}) do
    {repo, _number} = parse(card)
    ["runs", run, "jobs", job] = address |> String.split("/") |> Enum.take(-4)
    actions = "/api/v1/repos/#{setting(:org)}/#{repo}/actions"

    with {:ok, %{"jobs" => jobs}} <- answer("#{actions}/runs/#{run}/jobs", []),
         true <-
           Enum.any?(jobs, &(to_string(&1["id"]) == job)) ||
             {:error, "Gitea names no job #{job} in the run #{run}"},
         do: answer("#{actions}/jobs/#{job}/logs", decode_body: false)
  end

  @impl true
  @doc """
  Runs of Gitea Actions of each repo of the org that runs Actions (conductor#670): one list of the repos, then for each
  repo the newest page of its runs, and the page that holds the run after the `held` newest ones. Gitea lists the runs of
  a repo newest first. (It lists the jobs of a repo oldest first, so this read goes from the run to its jobs.)
  """
  @spec ci_runs(%{String.t() => pos_integer()}) ::
          {:ok, [Conductor.Adapters.GitHost.ci_run()]} | {:error, term()}
  def ci_runs(held) do
    with {:ok, repos} <- all("/api/v1/orgs/#{setting(:org)}/repos"),
         repos = Enum.filter(repos, &Actions.on?/1),
         {:ok, runs} <- GitHost.read_each(repos, &repo_runs(&1, Map.get(held, &1["name"], 0))),
         do: {:ok, Enum.concat(runs)}
  end

  defp repo_runs(%{"name" => name} = repo, held) do
    path = "/api/v1/repos/#{setting(:org)}/#{name}/actions/runs"
    size = page_size()

    with {:ok, pages} <-
           GitHost.read_each(
             Enum.uniq([1, div(held, size) + 1]),
             &get(path, limit: size, page: &1, exclude_pull_requests: true)
           ),
         do:
           {:ok,
            for(
              %{"workflow_runs" => runs} <- pages,
              run <- runs || [],
              do: Actions.run(repo, run)
            )}
  end

  @impl true
  @doc "The jobs of the run `run`, page by page (conductor#670). A run that a person deleted answers 404, and has none."
  @spec ci_jobs(Conductor.Adapters.GitHost.ci_run()) ::
          {:ok, [Conductor.Adapters.GitHost.ci_job()]} | {:error, term()}
  def ci_jobs(%{repo: repo, id: id}) do
    path = "/api/v1/repos/#{setting(:org)}/#{repo}/actions/runs/#{id}/jobs"

    case all(path) do
      {:ok, jobs} -> {:ok, Enum.map(jobs, &Actions.job/1)}
      {:error, "Gitea answered 404" <> _} -> {:ok, []}
      error -> error
    end
  end

  @impl true
  @doc "The workflow of the CI file `file` on `branch` of `repo` (`Conductor.Adapters.GitHost.Gitea.Workflows.needs/2`)."
  def ci_workflow(%{repo: repo, branch: branch, file: file}) do
    with {:ok, %{text: text}} <- file(repo, branch, "#{@workflows}/#{file}"),
         do: {:ok, Workflows.needs(file, text)}
  end

  # The body of a Gitea answer, read with the Req options `options`: `decode_body: false` gives a text that is no JSON,
  # such as the log of a job. No answer at all is an error too.
  defp answer(path, options) do
    case Req.get(req(:read_token), [url: path] ++ options) do
      {:ok, %{status: 200, body: body}} -> {:ok, body}
      {:ok, response} -> {:error, why(response)}
      {:error, exception} -> {:error, "Gitea gave no answer: #{inspect(exception)}"}
    end
  end

  @impl true
  @doc """
  What the pull request and master changed since the branch last held master (conductor#777). Its spec is the callback's.

  Gitea's list of the files of a pull request names a renamed file by its new path, and its old path as
  `previous_filename`: both count as changed. Gitea's compare of `head...master` names the files of each commit that
  the head lacks, a merge commit against its first parent. Only the line of master counts, from `master` through the
  first parent of each commit: a merge of master into another branch names files that the head holds already. An answer
  that holds fewer commits than it counts, or a commit of that line with no list of files, gives `:unknown`.
  """
  def newer_master(card, number, head, master) do
    {repo, _number} = parse(card)
    base = "/api/v1/repos/#{setting(:org)}/#{repo}"

    with {:ok, files} <- all("#{base}/pulls/#{number}/files"),
         {:ok, compare} <-
           get("#{base}/compare/#{head}...#{master}", verification: false, files: true),
         {:ok, names} <- jobs_of_master(repo),
         {:ok, %{ci: ci}} <- master_ci(repo, master, names) do
      {:ok, %{changed: changed(files), gained: gained(compare, master), master_ci: ci}}
    end
  end

  defp changed(files),
    do:
      for(
        file <- files,
        path <- [file["filename"], file["previous_filename"]],
        is_binary(path),
        do: path
      )

  # The names of the CI jobs that test each commit of master.
  defp jobs_of_master(repo), do: jobs_of_workflows(repo, "master", &Workflows.on_master/2)

  # The files of the commits of the line of master that a compare holds, or `:unknown`.
  defp gained(%{"total_commits" => count, "commits" => [_ | _] = commits}, master)
       when length(commits) == count do
    by_sha = Map.new(commits, &{&1["sha"], &1})
    lists = for sha <- [master | older(master, by_sha)], do: by_sha[sha]["files"]

    if Enum.all?(lists, &is_list/1),
      do: Enum.uniq(for(files <- lists, %{"filename" => name} <- files, do: name)),
      else: :unknown
  end

  defp gained(_compare, _master), do: :unknown

  # The newest commits of master that one read takes.
  @master_commits 20

  @impl true
  @doc """
  The newest commits of master of `repo`, back to the newest one whose CI passed (conductor#777). Its spec is the
  callback's. The first parent of each commit leads to the commit before it on master, so the commits of the branches
  stay out. One read takes the newest page of commits, and then the statuses of each of at most #{@master_commits}
  commits. The CI files of master name the CI jobs.
  """
  def master_commits(repo) do
    with {:ok, [%{"sha" => newest} | _older] = commits} <-
           get("/api/v1/repos/#{setting(:org)}/#{repo}/commits",
             sha: "master",
             stat: false,
             verification: false,
             files: false,
             limit: page_size()
           ),
         {:ok, names} <- jobs_of_master(repo) do
      by_sha = Map.new(commits, &{&1["sha"], &1})

      [newest | older(newest, by_sha)]
      |> Enum.take(@master_commits)
      |> to_newest_green(repo, names, by_sha, [])
    end
  end

  defp to_newest_green([], _repo, _names, _by_sha, read), do: {:ok, Enum.reverse(read)}

  defp to_newest_green([sha | older], repo, names, by_sha, read) do
    with {:ok, ci} <- master_ci(repo, sha, names) do
      commit = Map.merge(ci, %{sha: sha, card: Actions.merged_card(repo, by_sha[sha])})
      older = if ci.ci == "success", do: [], else: older
      to_newest_green(older, repo, names, by_sha, [commit | read])
    end
  end

  # The CI result of the commit `sha` of master over the jobs `names`, and its failed jobs (`Actions.master_ci/2`).
  defp master_ci(repo, sha, names) do
    with {:ok, statuses} <- commit_statuses(repo, sha),
         do: {:ok, Actions.master_ci(names, Map.new(jobs(statuses), &{&1["context"], state(&1)}))}
  end

  defp state(status) do
    if red?(status) and cancelled?(status),
      do: :cancelled,
      else: result(status) || :running
  end

  # The newest commit of master when the open pull request lacks it (conductor#49), or nil. Gitea stores the pull
  # request's `merge_base` some time after a push or an update, so a stored `merge_base` that is not the newest
  # commit of the base branch (`base.sha`) can be old (conductor#495). Then Gitea's compare API counts the commits of
  # master that the head lacks (`lacks/3`). A stored `merge_base` equal to `base.sha` needs no compare. A merged or
  # closed pull request is behind nothing.
  defp behind(repo, %{
         "state" => "open",
         "merge_base" => base,
         "head" => %{"sha" => head},
         "base" => %{"sha" => master}
       })
       when is_binary(head) and is_binary(master) and base != master,
       do: lacks(repo, head, master)

  defp behind(_repo, _pull), do: {:ok, nil}

  # `master` when the commit `head` lacks a commit of it, or nil: Gitea's compare of `head...master` counts the commits
  # of master after their merge base (conductor#495). Only a count of 0 holds master: an answer with no count is behind,
  # so the update runs, as before. A failed compare is an error: the Fact is unknown.
  defp lacks(repo, head, master) do
    with {:ok, compare} <-
           get("/api/v1/repos/#{setting(:org)}/#{repo}/compare/#{head}...#{master}", []),
         do: {:ok, if(compare["total_commits"] != 0, do: master)}
  end

  # The error of a merge that Gitea refused, from a fresh read of the pull request (conductor#308). A moved head comes
  # first (conductor#728): an update of the branch would end the CI run of its new commit. A failed read keeps the
  # refusal.
  defp refused_merge(repo, card, head, why) do
    with {:ok, %{"state" => "open"} = pull} <- find_pull(card),
         :ok <- at_head(pull, head),
         {:ok, master} when is_binary(master) <- behind(repo, pull) do
      {:error, {:behind_master, head, why}}
    else
      {:error, {:head_moved, _head, _newest}} = moved -> moved
      _not_behind -> {:error, {:not_merged, head, why}}
    end
  end

  # `:ok` when `head` is still the newest commit of the pull request (conductor#728).
  defp at_head(%{"head" => %{"sha" => head}}, head), do: :ok

  defp at_head(%{"head" => %{"sha" => newest}}, head),
    do: {:error, {:head_moved, head, newest}}

  # No pull request of the Card: `unlinked` numbers the open one on its branch that Gitea does not link, nil for none.
  defp unlinked(card) do
    {repo, number} = parse(card)

    with {:ok, pull} <-
           find(
             "/api/v1/repos/#{setting(:org)}/#{repo}/pulls",
             [state: "open"],
             &on_branch?(&1, number)
           ),
         do: {:ok, %{number: nil, head: nil, ci: nil, merged: false, unlinked: pull["number"]}}
  end

  # Whether the pull request's branch is the branch of Card `number`: `<anything>/<number>-<anything>` or
  # `<number>-<anything>`. Gitea names a deleted branch `refs/pull/<n>/head` in `ref`, and keeps its name in `label`.
  defp on_branch?(pull, number),
    do: String.match?(pull["head"]["label"] || pull["head"]["ref"] || "", ~r{(?:\A|/)#{number}-})

  @impl true
  @doc """
  Posts the result of the Check `check` on the commit `head` of the Card's repo: the commit status `conductor/<check>`,
  with the state `success`, `failure`, `pending` for `:wait` (conductor#470), or `error` for `:out_of_budget`, and the
  description `pass`, `fail`, `waits`, `out of budget`, or `<score>/<max>, pass` (or `, fail`) for a Score against its
  Threshold. So a red status always means a failed Check, never one that waits on CI or another outside work.
  """
  @spec post_status(String.t(), String.t(), String.t(), Conductor.Adapters.GitHost.check_result()) ::
          :ok | {:error, term()}
  def post_status(card, head, check, result) do
    {repo, _number} = parse(card)
    {state, description} = status(result)
    path = "/api/v1/repos/#{setting(:org)}/#{repo}/statuses/#{head}"
    json = %{context: @own_status <> check, state: state, description: description}
    response = Req.post!(req(:read_token), url: path, json: json)
    if response.status == 201, do: :ok, else: {:error, why(response)}
  end

  # The state and the description of the commit status of one result.
  defp status(:pass), do: {"success", "pass"}
  defp status(:fail), do: {"failure", "fail"}
  defp status(:wait), do: {"pending", "waits"}
  defp status({:wait, words}), do: {"pending", words}
  defp status(:out_of_budget), do: {"error", "out of budget"}

  defp status(%{score: score, max: max, threshold: threshold}) do
    {state, word} = if score >= threshold, do: {"success", "pass"}, else: {"failure", "fail"}
    {state, "#{score}/#{max}, #{word}"}
  end

  # The CI result of the statuses of a commit that a Gitea Actions job wrote: nil with none, `failure` when one of them
  # failed or gave an error (each reader of the result treats the two alike), `success` when each one passed, and
  # `pending` for any other mix. Gitea counts a `skipped` or a `warning` job as passed, so they count as passed here
  # too. Gitea gives the newest status of each context only. A status with no link, such as `hold`, has the target url
  # "" and does not count.
  defp ci(statuses), do: statuses |> jobs() |> combined()

  # The time CI turned green, in Unix seconds (conductor#537): the newest `updated_at` of the statuses that `ci/1`
  # counts, while they are green. Gitea stamps each status at its write, so a late read keeps the time. nil while CI is
  # not green.
  defp green_at(statuses) do
    if ci(statuses) == "success",
      do:
        statuses
        |> jobs()
        |> Enum.map(&unix(&1["updated_at"]))
        |> Enum.reject(&is_nil/1)
        |> Enum.max(fn -> nil end)
  end

  # The statuses that a Gitea Actions job wrote, but those that Conductor posted.
  defp jobs(statuses), do: statuses |> Enum.reject(&own?/1) |> Enum.filter(&actions_job?/1)

  # The names of the CI checks that reported a status on the commit, in any state (conductor#122): the statuses that a
  # Gitea Actions job wrote, as `ci/1` counts them.
  defp reported(statuses),
    do:
      statuses
      |> Enum.reject(&own?/1)
      |> Enum.filter(&actions_job?/1)
      |> Enum.map(& &1["context"])
      |> Enum.uniq()

  # The names of the CI checks whose status on the commit is pending (conductor#673): their job runs or waits for a
  # runner.
  defp running(statuses),
    do: statuses |> jobs() |> Enum.filter(&pending?/1) |> Enum.map(& &1["context"]) |> Enum.uniq()

  # The time each CI check of the commit ended, by its name, in Unix seconds (conductor#673): the time Gitea stamped on
  # its status that is not pending. A status with no time is left out.
  defp ended(statuses) do
    for status <- jobs(statuses),
        not pending?(status),
        at = unix(status["updated_at"]),
        is_integer(at),
        into: %{},
        do: {status["context"], at}
  end

  # A status that Conductor posted (conductor#54): CIGreen never reads it, whatever its link. Gitea gives each status
  # its context.
  defp own?(%{"context" => context}), do: String.starts_with?(context, @own_status)

  defp actions_job?(%{"target_url" => url}), do: url =~ @actions_run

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

  defp cancelled?(%{"description" => text}), do: String.starts_with?(text, "Canceled")

  @impl true
  @doc """
  Merges the Card's pull request at `head`, with the merge token: the open pull request that Gitea links to the Card
  (`pull_request/1`). It reads the Card's column first, and merges nothing for a Card in no column of the Board
  project. The call names `head` (`head_commit_id`), so Gitea refuses the merge
  when the pull request has a newer commit.

  When the branch has a newer commit than `head`, the merge gives `{:error, {:head_moved, head, newest}}`
  (conductor#728). The read before the merge shows it, and then the merge sends nothing. The read after a refusal shows
  a push that came between that read and the merge.

  A refused merge of a pull request whose branch lacks the newest master gives
  `{:error, {:behind_master, head, why}}` (conductor#49). After a refusal, the merge reads the pull request again and
  decides it from that read (conductor#308): master may move between the first read and the merge, as another merge in
  the same second moves it. When that read fails, the refusal is not `:behind_master`. Any other refusal gives
  `{:error, {:not_merged, head, why}}`.

  A pull request that is merged already gives `:ok`, at any head: the merge is done (conductor#307). A Card with no open
  or merged pull request gives `{:error, {:no_pull_request, card}}`.
  """
  @spec merge(String.t(), String.t()) :: :ok | {:error, term()}
  def merge(card, head) do
    {repo, _number} = parse(card)

    with {:ok, _column, _issue} <- in_project(card),
         {:ok, pull} <- open_pull(card),
         :ok <- at_head(pull, head) do
      path = "/api/v1/repos/#{setting(:org)}/#{repo}/pulls/#{pull["number"]}/merge"
      json = %{Do: "merge", head_commit_id: head}
      response = Req.post!(req(:merge_token), url: path, json: json)

      if response.status == 200,
        do: :ok,
        else: refused_merge(repo, card, head, why(response))
    end
  end

  @impl true
  @doc """
  Updates the branch of the Card's open pull request from master, with a merge commit (Gitea's
  `POST /repos/{owner}/{repo}/pulls/{index}/update`, conductor#49). Gitea answers 409 when master changed the same
  lines: `{:error, {:conflict, reason}}`, with Gitea's message. A merged pull request gives `:ok`: its branch needs no
  update (conductor#307). A Card with no open or merged pull request gives `{:error, {:no_pull_request, card}}`.

  Gitea answers an error, such as 500, to an update with nothing to merge (conductor#495): the branch got master
  between the read that picked the update and the update. After any other refusal, the update reads the pull request
  again; when that read shows the open branch holds the newest master, the update is done (`:ok`). A failed read keeps
  the refusal.

  Gitea also answers an empty 500 in a short fault (conductor#429). The Adapter sends the update once, and gives the
  5xx as an error. ObanUniqueJob tries the Command again later (conductor#588). The error says that Gitea answers 409
  for a conflict, so a 5xx is no conflict.
  """
  @spec update_branch(String.t()) :: :ok | {:error, {:conflict, String.t()} | term()}
  def update_branch(card) do
    {repo, _number} = parse(card)

    with {:ok, pull} <- open_pull(card),
         do: send_update(repo, card, pull["number"])
  end

  # Sends the update of the pull request `number` once.
  defp send_update(repo, card, number) do
    path = "/api/v1/repos/#{setting(:org)}/#{repo}/pulls/#{number}/update"
    response = Req.post!(req(:read_token), url: path, params: [style: "merge"])
    updated(repo, card, response)
  end

  defp updated(_repo, _card, %{status: 200}), do: :ok

  defp updated(_repo, _card, %{status: 409, body: %{"message" => message}}),
    do: {:error, {:conflict, message}}

  # Any other refusal, after a fresh read of the Card's open pull request: done when it holds the newest master
  # (conductor#495), else the refusal.
  defp updated(repo, card, response) do
    case fresh_behind(repo, card) do
      {:ok, nil} -> :ok
      _not_done -> {:error, refusal(response)}
    end
  end

  # The master commit that the Card's open pull request lacks, or nil, from a fresh read; `:error` when the read fails
  # or the pull request is not open.
  defp fresh_behind(repo, card) do
    case find_pull(card) do
      {:ok, %{"state" => "open"} = pull} -> behind(repo, pull)
      _no_open_pull -> :error
    end
  end

  # Gitea answers 409 for a conflict, so a 5xx is no conflict, and the error says so (conductor#429).
  defp refusal(%{status: status} = response) when status >= 500,
    do: why(response) <> ". Gitea answers 409 for a conflict, so this is no conflict."

  defp refusal(response), do: why(response)

  defp in_project(card), do: on_board(&in_board(&1, card))

  # The Card's open pull request, as Gitea's read of one pull request gives it; `:ok` for a merged one, whose merge is
  # done and whose branch needs no update (conductor#307); or `{:no_pull_request, card}` for none. The `with` of each
  # caller gives the `:ok` on as its own result.
  defp open_pull(card) do
    with {:ok, pull} <- find_pull(card) do
      case pull do
        %{"state" => "open"} -> {:ok, pull}
        %{"merged" => true} -> :ok
        _none -> {:error, {:no_pull_request, card}}
      end
    end
  end

  # The pull request that Gitea links to the Card (`pull_request/1`), as Gitea's read of one pull request gives it, or
  # nil.
  defp find_pull(card) do
    with {:ok, items} <- timeline(card), do: linked_pull(card, items)
  end

  # The same, from `items`, the Card's timeline.
  defp linked_pull(card, items) do
    {repo, _number} = parse(card)
    full_name = "#{setting(:org)}/#{repo}"

    case items |> Enum.filter(&closes?(&1, full_name)) |> pick() do
      nil -> {:ok, nil}
      linked -> get("/api/v1/repos/#{full_name}/pulls/#{linked["number"]}", [])
    end
  end

  defp closes?(%{"type" => "pull_ref", "ref_action" => "closes", "ref_issue" => pull}, full_name),
    do: get_in(pull, ["repository", "full_name"]) == full_name

  defp closes?(_item, _full_name), do: false

  # The linked pull request of the timeline that counts: the open one, else the merged one; the highest number of two.
  defp pick(items) do
    pulls = Enum.map(items, & &1["ref_issue"])

    newest(Enum.filter(pulls, &(&1["state"] == "open"))) ||
      newest(Enum.filter(pulls, &(get_in(&1, ["pull_request", "merged"]) == true)))
  end

  defp newest(pulls), do: Enum.max_by(pulls, & &1["number"], fn -> nil end)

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

  # Every item of a Gitea list, page by page, with the query `params`. Gitea answers `null` for an empty page of an
  # issue's timeline, which the cassette keeps as an empty body (test/cassettes/gitea_pull_request_pages.json): an
  # answer that is no list is a page with no items. The jobs of a run are a list under `jobs` (conductor#670).
  defp all(path, params \\ [], page \\ 1) do
    size = page_size()

    with {:ok, items} <- get(path, params ++ [limit: size, page: page]),
         items = items(items),
         {:ok, rest} <- rest(items, size, path, params, page),
         do: {:ok, items ++ rest}
  end

  defp items(%{"jobs" => jobs}), do: items(jobs)
  defp items(items), do: if(is_list(items), do: items, else: [])

  # The items of the pages after a full page; none after a page that is not full.
  defp rest(items, size, _path, _params, _page) when length(items) < size, do: {:ok, []}
  defp rest(_items, _size, path, params, page), do: all(path, params, page + 1)

  # A Gitea answer other than 200 is an error that names it; no answer at all raises.
  defp get(path, params) do
    response = Req.get!(req(:read_token), url: path, params: params)
    if response.status == 200, do: {:ok, response.body}, else: {:error, why(response)}
  end

  defp req(token) do
    headers = if key = setting(token), do: [authorization: "token #{key}"], else: []

    [base_url: setting(:url), retry: false, headers: headers ++ public_host()]
    |> Req.new()
    |> Req.merge(setting(:req_options) || [])
  end

  defp page_size, do: setting(:page_size) || @limit

  defp why(response), do: "Gitea answered #{response.status}: #{inspect(response.body)}"

  defp parse(card) do
    [repo, number] = String.split(card, "#", parts: 2)
    {repo, String.to_integer(number)}
  end
end
