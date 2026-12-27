defmodule Conductor.Adapters.GitHost.Gitea.Twin.Contract do
  @moduledoc """
  Keeps the Gitea twin the same as the real Gitea (the verified fake of docs/decisions/0022-gitea-twin.md). For each
  recorded real Gitea answer in `test/cassettes`, it sends the same call to a seeded twin, and compares the two answers:
  the status, and the type of each field that the Gitea Adapter reads. A recorded call that the twin does not know,
  or an answer that differs, is a difference that names the cassette, so CI fails when the twin drifts from Gitea.
  """

  alias Conductor.Adapters.GitHost.Gitea.Cassette
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.Adapters.GitHost.Gitea.Twin.Answers
  alias Conductor.Adapters.GitHost.Gitea.Twin.Route
  alias Conductor.Adapters.GitHost.Gitea.Twin.Router

  # The fields of each answer that the Gitea Adapter reads (lib/conductor/adapters/git_host/gitea.ex). In a list, the
  # fields of its first item; in a timeline, of its first `pull_ref` item, and of its first `label` item
  # (`@label_item`). An error answer: its message.
  @reads %{
    projects: [["id"], ["title"]],
    columns: [["id"], ["title"], ["sorting"]],
    column_issues: [
      ["id"],
      ["number"],
      ["title"],
      ["state"],
      ["milestone", "title"],
      ["repository", "full_name"]
    ],
    pulls: [
      ["number"],
      ["state"],
      ["merged"],
      ["head", "sha"],
      ["head", "ref"],
      ["head", "label"]
    ],
    pull: [
      ["number"],
      ["title"],
      ["state"],
      ["merged"],
      ["mergeable"],
      ["head", "sha"],
      ["merge_base"],
      ["base", "sha"],
      ["merge_commit_sha"]
    ],
    timeline: [
      ["type"],
      ["ref_action"],
      ["ref_issue", "number"],
      ["ref_issue", "state"],
      ["ref_issue", "pull_request", "merged"],
      ["ref_issue", "repository", "full_name"]
    ],
    edit_issue: [],
    status: [["state"], ["sha"], ["statuses"]],
    post_status: [],
    issue: [
      ["id"],
      ["body"],
      ["labels"],
      ["updated_at"],
      ["state"],
      ["projects"],
      ["milestone", "id"]
    ],
    pull_files: [["filename"]],
    pull_commits: [["sha"], ["parents"]],
    repo_issues: [["number"], ["title"], ["state"]],
    search_issues: [
      ["number"],
      ["title"],
      ["state"],
      ["milestone", "title"],
      ["repository", "full_name"],
      ["body"],
      ["pull_request", "merged_at"]
    ],
    milestone: [
      ["id"],
      ["title"],
      ["description"],
      ["state"],
      ["open_issues"],
      ["closed_issues"]
    ],
    edit_milestone: [],
    org_repos: [["name"], ["has_issues"]],
    milestones: [["id"], ["title"], ["open_issues"], ["closed_issues"]],
    dependencies: [["number"], ["title"], ["state"], ["repository", "full_name"]],
    contents: [["name"], ["path"], ["type"], ["content"], ["sha"], ["last_commit_sha"]],
    comments: [],
    user: [["login"]],
    issue_comments: [["id"], ["body"], ["user", "login"], ["updated_at"]],
    repo_comments: [["body"], ["created_at"]],
    pull_diff: [],
    archive: [],
    labels: [],
    remove_label: [],
    move: [],
    add: [],
    merge: [],
    update_pull: [],
    compare: [["total_commits"]],
    repo_runs: [["workflow_runs"], ["total_count"]],
    run_jobs: [["jobs"], ["total_count"]],
    job_logs: []
  }

  # The fields of the search of the org's Cards that the Gitea Adapter reads (`merged_since/1`, conductor#537).
  @card_search [["number"], ["repository", "full_name"], ["labels"]]

  # The fields of the same search that `texts/1` reads (conductor#596). The recording of `merged_since/1` does
  # not contain them.
  @text_search [["body"], ["created_at"]]

  # The fields of a `label` item of a timeline that the Gitea Adapter reads (`pull_request/1`, conductor#759).
  @label_item [["type"], ["user", "login"], ["label", "name"]]

  @doc "Each recorded real Gitea call and its answer, from every cassette, with its route (nil for an unknown call)."
  @spec recorded() :: [map()]
  def recorded do
    for path <- Enum.sort(Path.wildcard("test/cassettes/gitea_*.json")),
        name = Path.basename(path, ".json"),
        %{"request" => request, "response" => response} <-
          Cassette.read(name)["interactions"] do
      uri = URI.parse(request["uri"])

      %{
        cassette: name,
        call: "#{request["method"]} #{uri.path}",
        route: Router.route(request["method"], uri.path),
        query: URI.decode_query(uri.query || ""),
        # What a search asks for, `pulls` or `issues`, from the query that the cassette keeps apart (conductor#537).
        type: URI.decode_query(request["query_string"] || "")["type"],
        status: response["status"],
        body: response["body_json"]
      }
    end
  end

  @doc """
  The twin's answer to the same call as `recorded`, on a new test org seeded so the call finds its Card, pull
  request and CI result: `{status, body}`, or nil when the twin does not know the call.
  """
  @spec ask_twin(map()) :: {pos_integer(), term()} | nil
  def ask_twin(%{route: nil}), do: nil
  def ask_twin(%{route: {route, _params}} = recorded), do: send_call(route, recorded, seed())

  @doc "The differences between the recorded real answer and the twin's answer; [] when they match."
  @spec differences(map(), {pos_integer(), term()} | nil) :: [String.t()]
  def differences(recorded, nil),
    do: ["#{recorded.cassette}: the twin has no route for #{recorded.call}"]

  def differences(%{status: status} = recorded, {twin_status, _body}) when status != twin_status,
    do: ["#{recorded.cassette}: #{recorded.call} answered #{status}, the twin #{twin_status}"]

  def differences(%{status: status} = recorded, {_status, body}) when status >= 400,
    do: field_differences(recorded, [["message"]], recorded.body, body)

  def differences(%{route: {:timeline, _params}} = recorded, {_status, body}) do
    for {type, fields} <- [{"pull_ref", @reads.timeline}, {"label", @label_item}],
        difference <-
          field_differences(
            recorded,
            fields,
            first(of_type(recorded.body, type)),
            first(of_type(body, type))
          ),
        do: difference
  end

  def differences(
        %{route: {:search_issues, _params}, type: "issues"} = recorded,
        {_status, body}
      ),
      do:
        field_differences(
          recorded,
          if(match?([%{"body" => _text} | _rest], recorded.body),
            do: @card_search ++ @text_search,
            else: @card_search
          ),
          first(recorded.body),
          first(body)
        )

  def differences(%{route: {route, _params}} = recorded, {_status, body}),
    do: field_differences(recorded, @reads[route], first(recorded.body), first(body))

  # The items of the type `type` of a timeline; none for an empty page.
  defp of_type(items, type) when is_list(items), do: Enum.filter(items, &(&1["type"] == type))
  defp of_type(_empty_page, _type), do: []

  defp field_differences(_recorded, _fields, nil, _twin), do: []

  defp field_differences(recorded, _fields, _real, nil),
    do: ["#{recorded.cassette}: #{recorded.call}: the twin answered no item"]

  defp field_differences(recorded, fields, real, twin) do
    for field <- fields,
        type(get_in(real, field)) != type(get_in(twin, field)),
        do:
          "#{recorded.cassette}: #{recorded.call}: #{Enum.join(field, ".")} is " <>
            "#{type(get_in(real, field))} in Gitea, #{type(get_in(twin, field))} in the twin"
  end

  defp first([item | _rest]), do: item
  defp first([]), do: nil
  defp first(other), do: other

  defp type(value) when is_binary(value), do: :string
  defp type(value) when is_integer(value), do: :integer
  defp type(value) when is_boolean(value), do: :boolean
  defp type(nil), do: nil
  defp type(value) when is_map(value), do: :map
  defp type(value) when is_list(value), do: :list

  # A new test org with one Card on its Board, with a label, and its open pull request, which changes one file, with
  # green CI.
  defp seed do
    Twin.new_org()
    card = Twin.add_card()
    Twin.label(card, "Building")
    Twin.open_pull_request(card, "c0ffee1", ["lib/conductor.ex"])
    Twin.ci(card, "success")
    %{repo: "conductor", card: card, issue: issue_id(card), pull: Twin.pull_request(card).number}
  end

  defp send_call(:projects, recorded, _seed), do: get(org_path("/projects"), recorded.query)

  defp send_call(:columns, recorded, _seed),
    do: get(org_path("/projects/5/columns"), recorded.query)

  defp send_call(:column_issues, recorded, _seed),
    do: get(org_path("/projects/5/columns/21/issues"), recorded.query)

  defp send_call(:move, _recorded, seed),
    do: post(org_path("/projects/5/issues/#{seed.issue}/move"), %{column_id: 22})

  # The add of a Card in no column.
  defp send_call(:add, _recorded, seed) do
    Twin.take_off_board(seed.card)
    post(org_path("/projects/5/columns/21/issues/#{seed.issue}"), nil)
  end

  # Gitea gives null `projects` for an issue in no project (conductor#49): the twin's Card is then off the Board too.
  defp send_call(:issue, %{body: %{"projects" => nil}}, seed) do
    Twin.take_off_board(seed.card)
    get(repo_path(seed.repo, "/issues/1"), %{})
  end

  # An issue in a milestone (conductor#425): the twin's Card is in a milestone of the same title.
  defp send_call(:issue, %{body: %{"milestone" => %{"title" => title}}}, seed) do
    Twin.put_milestone(seed.card, title)
    get(repo_path(seed.repo, "/issues/1"), %{})
  end

  defp send_call(:issue, _recorded, seed), do: get(repo_path(seed.repo, "/issues/1"), %{})

  # The recorded 404 is the timeline of an issue of a repository that does not exist.
  defp send_call(:timeline, %{status: 404} = recorded, _seed),
    do: get(repo_path("nosuchrepo", "/issues/1/timeline"), recorded.query)

  defp send_call(:timeline, recorded, seed),
    do: get(repo_path(seed.repo, "/issues/1/timeline"), recorded.query)

  # A merged pull request names its merge commit, and an open one none (conductor#514): the twin merges the seed's pull
  # request when the recorded one is merged.
  defp send_call(:pull, %{body: %{"merged" => true}}, seed) do
    Twin.owner_merges(seed.card)
    get(repo_path(seed.repo, "/pulls/#{seed.pull}"), %{})
  end

  defp send_call(:pull, _recorded, seed),
    do: get(repo_path(seed.repo, "/pulls/#{seed.pull}"), %{})

  defp send_call(:edit_issue, _recorded, seed),
    do: patch(repo_path(seed.repo, "/issues/1"), %{state: "closed"})

  defp send_call(:comments, _recorded, seed),
    do:
      post(repo_path(seed.repo, "/issues/1/comments"), %{body: "A change of an approved input."})

  # The search of the org's Cards of any state (conductor#537).
  defp send_call(:search_issues, %{type: "issues"}, _seed),
    do:
      get("/api/v1/repos/issues/search", %{"owner" => org(), "type" => "issues", "state" => "all"})

  # The search of the org's merged pull requests (conductor#581): the twin merges the seed's pull request first.
  defp send_call(:search_issues, _recorded, seed) do
    Twin.owner_merges(seed.card)

    get("/api/v1/repos/issues/search", %{"owner" => org(), "type" => "pulls", "state" => "closed"})
  end

  defp send_call(:user, _recorded, _seed), do: get("/api/v1/user", %{})

  defp send_call(:issue_comments, _recorded, seed) do
    post(repo_path(seed.repo, "/issues/1/comments"), %{body: "Stop: a comment of the twin."})
    get(repo_path(seed.repo, "/issues/1/comments"), %{})
  end

  # The comments of a repo (conductor#596): the seeded Card gets one first.
  defp send_call(:repo_comments, _recorded, seed) do
    Twin.comment(seed.card, "A comment of the twin.", "owner")
    get(repo_path(seed.repo, "/issues/comments"), %{"since" => "2026-12-01T00:00:00Z"})
  end

  defp send_call(:org_repos, _recorded, _seed), do: get(org_path("/repos"), %{})

  defp send_call(:pull_diff, _recorded, seed),
    do: get(repo_path(seed.repo, "/pulls/#{seed.pull}.diff"), %{})

  # The archive of a commit that the twin holds files of (conductor#198).
  defp send_call(:archive, _recorded, seed) do
    Twin.commit_tree(seed.repo, "c0ffee1", %{
      "mix.exs" => "defmodule Conductor.MixProject do\nend\n"
    })

    get(repo_path(seed.repo, "/archive/c0ffee1.tar.gz"), %{})
  end

  defp send_call(:pull_files, recorded, seed),
    do: get(repo_path(seed.repo, "/pulls/#{seed.pull}/files"), recorded.query)

  defp send_call(:pull_commits, recorded, seed),
    do: get(repo_path(seed.repo, "/pulls/#{seed.pull}/commits"), recorded.query)

  defp send_call(:labels, _recorded, seed),
    do: post(repo_path(seed.repo, "/issues/1/labels"), %{labels: ["Building"]})

  # The remove of the seeded label, by the id that the twin's read of the issue gives.
  defp send_call(:remove_label, _recorded, seed) do
    {200, %{"labels" => [%{"id" => id}]}} = get(repo_path(seed.repo, "/issues/1"), %{})
    send_twin(:delete, repo_path(seed.repo, "/issues/1/labels/#{id}"), [])
  end

  # The recorded 404 is a call about a repository that does not exist.
  defp send_call(:pulls, %{status: 404} = recorded, _seed),
    do: get(repo_path("nosuchrepo", "/pulls"), recorded.query)

  defp send_call(:pulls, recorded, seed) do
    if recorded.query["state"] == "closed", do: Twin.owner_merges(seed.card)
    get(repo_path(seed.repo, "/pulls"), recorded.query)
  end

  # The issues of a milestone (conductor#302): the seeded Card is in the milestone that the call names.
  defp send_call(:repo_issues, recorded, seed) do
    if milestone = recorded.query["milestones"], do: Twin.put_milestone(seed.card, milestone)
    get(repo_path(seed.repo, "/issues"), recorded.query)
  end

  # The milestone that the call names by its title (conductor#302), which holds the seeded Card.
  defp send_call(:milestone, %{call: "GET " <> path} = recorded, seed) do
    title = path |> Path.basename() |> URI.decode()
    Twin.put_milestone(seed.card, title)

    get(
      repo_path(seed.repo, "/milestones/#{URI.encode(title, &URI.char_unreserved?/1)}"),
      recorded.query
    )
  end

  # The close of a milestone (conductor#425) that holds the seeded Card.
  defp send_call(:edit_milestone, _recorded, seed) do
    Twin.put_milestone(seed.card, "Usability")
    patch(repo_path(seed.repo, "/milestones/1"), %{state: "closed"})
  end

  # The seeded Card waits on a second Card, which is closed, as the recorded blockers are.
  defp send_call(:dependencies, _recorded, seed) do
    blocker = Twin.add_card(seed.repo)
    Twin.close(blocker)
    Twin.depend(seed.card, blocker)
    get(repo_path(seed.repo, "/issues/1/dependencies"), %{})
  end

  # A recorded 404 of the repository `nosuchrepo` is a file of a repository that does not exist (conductor#310).
  defp send_call(
         :contents,
         %{status: 404, call: "GET /api/v1/repos/dendral/nosuchrepo/" <> file} = recorded,
         _seed
       ),
       do: get(repo_path("nosuchrepo", "/#{file}"), recorded.query)

  # The other recorded 404 is a file that master lacks.
  defp send_call(:contents, %{status: 404} = recorded, seed),
    do: get(repo_path(seed.repo, "/contents/NO-SUCH-FILE.md"), recorded.query)

  # The CI files of a commit (conductor#122): Gitea lists the folder, and gives each file of it.
  defp send_call(:contents, %{call: "GET " <> path} = recorded, seed) do
    if String.contains?(path, "/.gitea/workflows"),
      do: workflows(recorded, seed),
      else: roadmap_graph(recorded, seed)
  end

  defp send_call(:status, _recorded, seed),
    do: get(repo_path(seed.repo, "/commits/c0ffee1/status"), %{})

  # The jobs of the run of the twin's CI job, and the job's log (conductor#341).
  defp send_call(:run_jobs, _recorded, seed),
    do: get(repo_path(seed.repo, "/actions/runs/1/jobs"), %{})

  defp send_call(:job_logs, _recorded, seed),
    do: get(repo_path(seed.repo, "/actions/jobs/1/logs"), %{})

  # A commit status that Conductor posts on the newest commit (conductor#54).
  defp send_call(:post_status, _recorded, seed),
    do:
      post(repo_path(seed.repo, "/statuses/c0ffee1"), %{
        context: "conductor/CIEnded",
        state: "failure",
        description: "fail"
      })

  # The recorded 409 is a merge at a commit that is no longer the newest.
  defp send_call(:merge, %{status: 409}, seed),
    do: post(repo_path(seed.repo, "/pulls/#{seed.pull}/merge"), merge_at("0ld"))

  # The recorded 405 is a merge of a branch behind master that master conflicts with (conductor#49).
  defp send_call(:merge, %{status: 405}, seed) do
    Twin.move_master(seed.card)
    Twin.conflict(seed.card)
    post(repo_path(seed.repo, "/pulls/#{seed.pull}/merge"), merge_at("c0ffee1"))
  end

  defp send_call(:merge, _recorded, seed),
    do: post(repo_path(seed.repo, "/pulls/#{seed.pull}/merge"), merge_at("c0ffee1"))

  # The update of a branch behind master (conductor#49); the recorded 409 is a branch that master conflicts with.
  defp send_call(:update_pull, %{status: 409} = recorded, seed) do
    Twin.move_master(seed.card)
    Twin.conflict(seed.card)
    post_query(repo_path(seed.repo, "/pulls/#{seed.pull}/update"), recorded.query)
  end

  defp send_call(:update_pull, recorded, seed) do
    Twin.move_master(seed.card)
    post_query(repo_path(seed.repo, "/pulls/#{seed.pull}/update"), recorded.query)
  end

  # The compare of a pull request's head with master (conductor#495): a recorded count above 0 is a branch behind
  # master.
  defp send_call(:compare, recorded, seed) do
    if recorded.body["total_commits"] > 0, do: Twin.move_master(seed.card)
    {200, pull} = get(repo_path(seed.repo, "/pulls/#{seed.pull}"), %{})
    get(repo_path(seed.repo, "/compare/#{pull["head"]["sha"]}...#{pull["base"]["sha"]}"), %{})
  end

  defp workflows(%{call: "GET " <> path} = recorded, seed) do
    [_, rest] = String.split(path, "/contents/", parts: 2)
    file = if rest == ".gitea/workflows", do: rest <> "/pr-qa.yml", else: rest
    Twin.commit_file(seed.repo, file, "name: PR QA\n")
    get(repo_path(seed.repo, "/contents/#{rest}"), recorded.query)
  end

  defp roadmap_graph(recorded, seed) do
    Twin.commit_file(seed.repo, "ROADMAP-GRAPH.md", "# Roadmap Graph\n")
    get(repo_path(seed.repo, "/contents/ROADMAP-GRAPH.md"), recorded.query)
  end

  defp merge_at(head), do: %{Do: "merge", head_commit_id: head}

  # The calls name the test org that seed/0 made, as the Gitea Adapter's calls do (Twin.Route).
  defp get(path, query), do: send_twin(:get, path, params: query)
  defp post(path, nil), do: send_twin(:post, path, [])
  defp post(path, json), do: send_twin(:post, path, json: json)
  defp post_query(path, query), do: send_twin(:post, path, params: query)
  defp patch(path, json), do: send_twin(:patch, path, json: json)

  defp send_twin(method, path, options) do
    options =
      [method: method, url: Twin.url() <> path, headers: Route.headers(), retry: false] ++ options

    answer(Req.request!(options))
  end

  defp answer(%Req.Response{status: status, body: body}), do: {status, body}

  defp org_path(path), do: "/api/v1/orgs/#{org()}#{path}"
  defp repo_path(repo, path), do: "/api/v1/repos/#{org()}/#{repo}#{path}"

  defp org, do: Application.fetch_env!(:conductor, Conductor.Adapters.GitHost.Gitea)[:org]

  defp issue_id(card) do
    Twin.update(Route.test_org(), &{Answers.issue(&1, card).id, &1})
  end
end
