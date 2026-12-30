defmodule Conductor.Adapters.GitHost.Gitea.Twin.Router do
  @moduledoc """
  The HTTP side of the Gitea twin (`Conductor.Adapters.GitHost.Gitea.Twin`). Bandit serves it on a local port. It finds the route of
  each call (`route/2`), takes a failure on demand when a test set one, and answers from the twin's state
  (`Conductor.Adapters.GitHost.Gitea.Twin.Answers`).

  It answers only the routes that the Gitea Adapter calls. A call to any other route fails loud: it answers 501 with a
  message that names the call, and the Gitea Adapter's error carries that message. A new Gitea call of the Adapter adds
  its route here in the same pull request.
  """

  @behaviour Plug

  import Plug.Conn

  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.Adapters.GitHost.Gitea.Twin.Answers
  alias Conductor.Adapters.GitHost.Gitea.Twin.Route

  @parsers Plug.Parsers.init(parsers: [:json], pass: ["*/*"], json_decoder: Jason)

  @doc """
  The route of one call, with the params of its path: `{route, params}`, or nil for a call that the twin does not
  know. `Conductor.Adapters.GitHost.Gitea.Twin.Contract` reads each recorded call with it.
  """
  @spec route(String.t(), String.t()) :: {atom(), map()} | nil
  def route(method, path), do: path |> String.split("/", trim: true) |> match(method)

  defp match(["api", "v1", "user"], "GET"), do: {:user, %{}}

  defp match(["api", "v1", "orgs", org, "projects"], "GET"), do: {:projects, %{"org" => org}}

  defp match(["api", "v1", "orgs", org, "projects", project, "columns"], "GET"),
    do: {:columns, %{"org" => org, "project" => project}}

  defp match(["api", "v1", "orgs", org, "projects", project, "columns", column, "issues"], "GET"),
    do: {:column_issues, %{"org" => org, "project" => project, "column" => column}}

  defp match(
         ["api", "v1", "orgs", org, "projects", project, "columns", column, "issues", issue],
         "POST"
       ),
       do: {:add, %{"org" => org, "project" => project, "column" => column, "issue" => issue}}

  defp match(["api", "v1", "orgs", org, "projects", project, "issues", issue, "move"], "POST"),
    do: {:move, %{"org" => org, "project" => project, "issue" => issue}}

  # Gitea's search of the issues of every repo, with the org in the query's `owner` (conductor#483).
  defp match(["api", "v1", "repos", "issues", "search"], "GET"), do: {:search_issues, %{}}

  # The comments of each issue of a repo in one list (conductor#596).
  defp match(["api", "v1", "repos", org, repo, "issues", "comments"], "GET"),
    do: {:repo_comments, %{"org" => org, "repo" => repo}}

  # The repos of the org, and the milestones of one repo (conductor#485).
  defp match(["api", "v1", "orgs", org, "repos"], "GET"), do: {:org_repos, %{"org" => org}}

  defp match(["api", "v1", "repos", org, repo, "milestones"], "GET"),
    do: {:milestones, %{"org" => org, "repo" => repo}}

  # Gitea finds a milestone by its id or by its title, which the path holds encoded (conductor#302).
  defp match(["api", "v1", "repos", org, repo, "milestones", id], "GET"),
    do: {:milestone, %{"org" => org, "repo" => repo, "id" => URI.decode(id)}}

  # Gitea's edit of a milestone, such as its close (conductor#425).
  defp match(["api", "v1", "repos", org, repo, "milestones", id], "PATCH"),
    do: {:edit_milestone, %{"org" => org, "repo" => repo, "id" => URI.decode(id)}}

  defp match(["api", "v1", "repos", org, repo, "issues", number, "dependencies"], "GET"),
    do: {:dependencies, %{"org" => org, "repo" => repo, "number" => number}}

  # The write and the removal of a dependency (conductor#338): the body names the blocking issue.
  defp match(["api", "v1", "repos", org, repo, "issues", number, "dependencies"], "POST"),
    do: {:link_blocker, %{"org" => org, "repo" => repo, "number" => number}}

  defp match(["api", "v1", "repos", org, repo, "issues", number, "dependencies"], "DELETE"),
    do: {:unlink_blocker, %{"org" => org, "repo" => repo, "number" => number}}

  defp match(["api", "v1", "repos", org, repo, "contents" | path], method)
       when method in ["GET", "POST", "PUT"],
       do:
         {%{"GET" => :contents, "POST" => :create_file, "PUT" => :update_file}[method],
          %{"org" => org, "repo" => repo, "path" => Enum.join(path, "/")}}

  defp match(["api", "v1", "repos", org, repo, "branches"], "POST"),
    do: {:create_branch, %{"org" => org, "repo" => repo}}

  defp match(["api", "v1", "repos", org, repo, "issues", number], "GET"),
    do: {:issue, %{"org" => org, "repo" => repo, "number" => number}}

  defp match(["api", "v1", "repos", org, repo, "issues", number], "PATCH"),
    do: {:edit_issue, %{"org" => org, "repo" => repo, "number" => number}}

  defp match(["api", "v1", "repos", org, repo, "issues", number, "timeline"], "GET"),
    do: {:timeline, %{"org" => org, "repo" => repo, "number" => number}}

  # Gitea's diff of a pull request is the path of the pull request with `.diff` (conductor#165).
  defp match(["api", "v1", "repos", org, repo, "pulls", number], "GET") do
    if String.ends_with?(number, ".diff"),
      do: {:pull_diff, %{"org" => org, "repo" => repo, "file" => number}},
      else: {:pull, %{"org" => org, "repo" => repo, "number" => number}}
  end

  # The archive of a commit or a branch, such as `<sha>.tar.gz` (conductor#198).
  defp match(["api", "v1", "repos", org, repo, "archive", archive], "GET"),
    do: {:archive, %{"org" => org, "repo" => repo, "archive" => archive}}

  defp match(["api", "v1", "repos", org, repo, "issues", number, "labels"], "POST"),
    do: {:labels, %{"org" => org, "repo" => repo, "number" => number}}

  defp match(["api", "v1", "repos", org, repo, "issues", number, "labels", id], "DELETE"),
    do: {:remove_label, %{"org" => org, "repo" => repo, "number" => number, "id" => id}}

  defp match(["api", "v1", "repos", org, repo, "issues", number, "comments"], "POST"),
    do: {:comments, %{"org" => org, "repo" => repo, "number" => number}}

  defp match(["api", "v1", "repos", org, repo, "issues", number, "comments"], "GET"),
    do: {:issue_comments, %{"org" => org, "repo" => repo, "number" => number}}

  defp match(["api", "v1", "repos", org, repo, "pulls", number, "files"], "GET"),
    do: {:pull_files, %{"org" => org, "repo" => repo, "number" => number}}

  # The commits of a pull request (conductor#544).
  defp match(["api", "v1", "repos", org, repo, "pulls", number, "commits"], "GET"),
    do: {:pull_commits, %{"org" => org, "repo" => repo, "number" => number}}

  defp match(["api", "v1", "repos", org, repo, "pulls"], "GET"),
    do: {:pulls, %{"org" => org, "repo" => repo}}

  defp match(["api", "v1", "repos", org, repo, "commits", sha, "status"], "GET"),
    do: {:status, %{"org" => org, "repo" => repo, "sha" => sha}}

  defp match(["api", "v1", "repos", org, repo, "statuses", sha], "POST"),
    do: {:post_status, %{"org" => org, "repo" => repo, "sha" => sha}}

  defp match(["api", "v1", "repos", org, repo, "pulls", number, "merge"], "POST"),
    do: {:merge, %{"org" => org, "repo" => repo, "number" => number}}

  defp match(["api", "v1", "repos", org, repo, "pulls", number, "update"], "POST"),
    do: {:update_pull, %{"org" => org, "repo" => repo, "number" => number}}

  # Gitea's compare of two commits, `base...head` (conductor#495).
  defp match(["api", "v1", "repos", org, repo, "compare", basehead], "GET"),
    do: {:compare, %{"org" => org, "repo" => repo, "basehead" => basehead}}

  # The commits of a branch, the newest first (conductor#777).
  defp match(["api", "v1", "repos", org, repo, "commits"], "GET"),
    do: {:commits, %{"org" => org, "repo" => repo}}

  # The runs of Gitea Actions of a repo, newest first (conductor#670).
  defp match(["api", "v1", "repos", org, repo, "actions", "runs"], "GET"),
    do: {:repo_runs, %{"org" => org, "repo" => repo}}

  # The jobs of a run of Gitea Actions, and the log of one job (conductor#341).
  defp match(["api", "v1", "repos", org, repo, "actions", "runs", run, "jobs"], "GET"),
    do: {:run_jobs, %{"org" => org, "repo" => repo, "run" => run}}

  defp match(["api", "v1", "repos", org, repo, "actions", "jobs", job, "logs"], "GET"),
    do: {:job_logs, %{"org" => org, "repo" => repo, "job" => job}}

  defp match(_segments, _method), do: nil

  @impl Plug
  def init(options), do: options

  @impl Plug
  def call(conn, _options) do
    conn = conn |> fetch_query_params() |> Plug.Parsers.call(@parsers)

    case route(conn.method, conn.request_path) do
      nil ->
        reply(conn, {501, %{"message" => "the Gitea twin has no route for #{describe(conn)}"}})

      # The params of the path win over those of the query and the body: the body of a dependency names the blocker's
      # own `repo` (conductor#338), which `request_body` keeps.
      {route, path_params} ->
        params =
          conn.query_params
          |> Map.merge(conn.body_params)
          |> Map.merge(path_params)
          |> Map.put("request_body", conn.body_params)

        reply(conn, Twin.update(Route.org_of(conn), &answer(&1, route, params)))
    end
  end

  # A failure on demand for this call wins over the twin's answer, once. The race of a merge (conductor#308) moves
  # master first, then refuses the merge. The race of a push (conductor#728) moves the branch first, and the twin
  # answers the merge as usual. A page that repeats (conductor#797) is the answer for that page.
  defp answer(state, route, params) do
    now = state.now
    {answer, state} = state |> Answers.count_request(route, params) |> take_fault(route, params)
    {{:at, now, answer}, state}
  end

  defp take_fault(state, route, params) do
    repo = Answers.repo_of(state, route, params)

    case Answers.pop_fault(state, repo, route) do
      {nil, state} ->
        Answers.answer(state, route, params)

      {:master_moves, state} ->
        Answers.race(state, repo)

      {{:head_moves, card, head}, state} ->
        state |> Answers.push(card, head, "") |> Answers.answer(route, params)

      {{:page, page}, state} ->
        Answers.answer(state, route, %{params | "page" => to_string(page)})

      {kind, state} ->
        {{:fault, kind}, state}
    end
  end

  # Gitea's clock in the `Date` header, as every answer of Gitea has it (conductor#797).
  defp reply(conn, {:at, now, answer}) do
    conn
    |> put_resp_header("date", Calendar.strftime(now, "%a, %d %b %Y %H:%M:%S GMT"))
    |> reply(answer)
  end

  defp reply(conn, {:fault, status}),
    do:
      reply(conn, {status, %{"message" => "the Gitea twin failed on demand: #{describe(conn)}"}})

  defp reply(conn, {status, ""}), do: send_resp(conn, status, "")

  defp reply(conn, {status, {:text, text}}) do
    conn
    |> put_resp_content_type("text/plain")
    |> send_resp(status, text)
  end

  defp reply(conn, {status, {:binary, bytes}}) do
    conn
    |> put_resp_content_type("application/octet-stream", nil)
    |> send_resp(status, bytes)
  end

  defp reply(conn, {status, json}) do
    conn
    |> put_resp_content_type("application/json")
    |> send_resp(status, Jason.encode!(json))
  end

  defp describe(conn), do: "#{conn.method} #{conn.request_path}"
end
