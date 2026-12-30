defmodule Conductor.Adapters.GitHost.Gitea.Twin.Answers do
  @moduledoc """
  The Gitea answers of the twin (`Conductor.Adapters.GitHost.Gitea.Twin`), on its state: one map that the twin's Agent holds. Each
  `answer/3` gives `{{status, json}, new_state}` for one call, in the shape the recorded real answers of
  `test/cassettes` show. `Conductor.Adapters.GitHost.Gitea.Twin.Contract` checks the shape against those answers.

  The state of one test org: the org and Board names of the Gitea Adapter's config, the ids and titles of the Board's
  columns, the next issue id, each repository with its Cards (issues, each with its state, title, text, labels,
  comments and the Cards it depends on), pull requests (each with the files it changes and the link that Gitea sets
  from it to its Card, its merge base and whether master conflicts with it), the newest commit of master, and CI
  results, its branches
  with their files (master first), and the failures on demand. A Card in no column of the Board has the column nil.
  """

  # The ids of the real Board (test/cassettes), so a twin answer reads like a real one. A test org can renumber them.
  @project_id 5
  @columns [{21, "Draft"}, {22, "Build"}, {23, "Review"}, {24, "Done"}]
  @not_found {404, %{"message" => "not found"}}
  # The Owner's Gitea login, as config/config.exs names it for the Measures Sensor (conductor#94).
  @owner "the-owner"
  # The account of the Gitea Adapter's tokens: the twin checks no token, so each call is this account's
  # (conductor#165). A test writes a comment of another account with `Twin.comment/3`.
  @login "conductor"

  @doc """
  The state of a new twin, for the org and Board project of the Gitea Adapter's config, with `card_body` the text of
  each new Card. The org holds the repo `guides`, as each Dendral org holds dendral/guides: the code review reads its
  guides at master (conductor#300).
  """
  @spec new(keyword(), String.t()) :: map()
  def new(config, card_body),
    do: put_repo(new_state(config, card_body), "guides")

  defp new_state(config, card_body),
    do: %{
      card_body: card_body,
      org: Keyword.fetch!(config, :org),
      project: Keyword.fetch!(config, :project),
      columns: @columns,
      next_id: 1000,
      repos: %{},
      faults: %{},
      # Gitea's clock, in whole seconds (conductor#797): `tick` seconds pass after each change of a Card.
      now: DateTime.utc_now(:second),
      tick: 1,
      # Each request that the twin answered, the newest first: its route, and its Card or nil.
      requests: []
    }

  @doc """
  The state `next`, with the time of the twin's clock as the `updated_at` of each Card that differs from the state
  `before` (conductor#797). Gitea 28.3.0 does so for a new Card, a comment, a label, a move, and an edit of the title,
  the text, the state and the milestone. A link and its removal update both Cards. A deleted Card leaves the
  dependencies of the other Cards, and updates none of them.
  """
  @spec stamp(map(), map()) :: map()
  def stamp(%{repos: repos}, %{repos: repos} = next), do: next

  def stamp(before, next) do
    was = issues(before)
    now = issues(next)

    changed =
      for {card, issue} <- now, name <- touched(card, issue, was[card], now), do: parse(name)

    stamped =
      for {repo, number} <- changed, reduce: next do
        state -> put_in(state, [:repos, repo, :issues, number, :updated_at], next.now)
      end

    if changed == [], do: next, else: pass_time(stamped, next.tick)
  end

  # The Cards that the change from the issue `old` to `issue` of `card` updates: the Card, and the other end of each new
  # or removed link.
  defp touched(card, issue, old, now) do
    linked = blockers(issue)
    was = blockers(old)
    links = Enum.filter((linked -- was) ++ (was -- linked), &is_map_key(now, &1))
    if links != [] or fields(issue) != fields(old), do: [card | links], else: []
  end

  defp fields(nil), do: nil
  defp fields(issue), do: Map.drop(issue, [:blockers, :updated_at])

  defp issues(state),
    do:
      for(
        {repo, r} <- state.repos,
        {n, issue} <- r.issues,
        into: %{},
        do: {"#{repo}##{n}", issue}
      )

  defp blockers(nil), do: []
  defp blockers(issue), do: issue.blockers

  @doc "The state with `seconds` more on the twin's clock (conductor#797)."
  @spec pass_time(map(), non_neg_integer()) :: map()
  def pass_time(state, seconds), do: Map.update!(state, :now, &DateTime.add(&1, seconds))

  @doc "The state with one more request, of `route` with the `params` of its path (conductor#797)."
  @spec count_request(map(), atom(), map()) :: map()
  def count_request(state, route, params) do
    card = if params["number"], do: "#{params["repo"]}##{params["number"]}"
    Map.update!(state, :requests, &[{route, card} | &1])
  end

  @doc "A new Card in Draft in `repo`, which the first Card makes: `{card, new_state}`."
  @spec add_card(map(), String.t()) :: {String.t(), map()}
  def add_card(state, repo) do
    state = put_repo(state, repo)

    number = state.repos[repo].next + 1

    issue = %{
      id: state.next_id,
      number: number,
      column: "Draft",
      # The title of another project of the organization that holds the Card, such as the harness's board.
      other_project: nil,
      state: "open",
      title: "Card #{number} of #{repo}",
      blockers: [],
      # The title of the repo's milestone that holds the Card, or nil for none (conductor#302).
      milestone: nil,
      labels: [],
      body: state.card_body,
      comments: [],
      # The time of the newest change of the Card, which `stamp/2` sets (conductor#797).
      updated_at: nil,
      # The time Gitea saw the Card filed (conductor#596).
      created_at: now(),
      # The moves of the issue between the Board's columns, oldest first (conductor#122): its timeline holds one
      # item for its add to the Board and one for each move. Each move names its type, its account and the count of
      # the comments before it, so the timeline holds the moves and the comments in order (conductor#740). Each add and
      # each removal of a label is an item here too, of the type `label` (conductor#759).
      moves: [%{type: "project_board", by: @owner, comments: 0}]
    }

    state =
      state
      |> Map.update!(:next_id, &(&1 + 1))
      |> put_in([:repos, repo, :next], number)
      |> put_in([:repos, repo, :issues, number], issue)

    {"#{repo}##{number}", state}
  end

  @doc "A new Card in Draft with the name `card`, such as `conductor#501`: `{card, new_state}` (conductor#797)."
  @spec put_card(map(), String.t()) :: {String.t(), map()}
  def put_card(state, card) do
    {repo, number} = parse(card)
    state = put_repo(state, repo)
    next = state.repos[repo].next

    {card, state} = state |> put_in([:repos, repo, :next], number - 1) |> add_card(repo)
    {card, put_in(state, [:repos, repo, :next], max(next, number))}
  end

  @doc "The state with the field `field` of the Card's issue as `value`, such as its title (conductor#797)."
  @spec put_field(map(), String.t(), atom(), term()) :: map()
  def put_field(state, card, field, value) do
    {repo, number} = parse(card)
    put_in(state, [:repos, repo, :issues, number, field], value)
  end

  @doc "The state with no Card `card`, and no dependency on it (conductor#797)."
  @spec delete(map(), String.t()) :: map()
  def delete(state, card) do
    {repo, number} = parse(card)
    {_issue, state} = pop_in(state, [:repos, repo, :issues, number])

    for {repo, r} <- state.repos, {number, _issue} <- r.issues, reduce: state do
      state ->
        update_in(state, [:repos, repo, :issues, number, :blockers], &List.delete(&1, card))
    end
  end

  # The state with the repository `repo`, which it makes when the state lacks it.
  defp put_repo(state, repo),
    do:
      update_in(
        state.repos,
        &Map.put_new(&1, repo, %{
          next: 0,
          issues: %{},
          # Each milestone of the repo by its title: its id, its description and its state (conductor#302,
          # conductor#425).
          milestones: %{},
          pulls: %{},
          statuses: %{},
          # The time CI reported its result on each commit, as Gitea stamps each status (conductor#537).
          ci_times: %{},
          posted: %{},
          posts: 0,
          # The log of the twin's CI job, and the count of the reads of every log (conductor#674). `more_logs` holds the
          # log of each other failed job, by the job's id (conductor#737).
          job_log: "1 test, 1 failure\n",
          more_logs: %{},
          log_reads: 0,
          # Each run of `put_ci_run/3`, as Gitea lists it, with its jobs, by its id (conductor#670).
          ci_runs: %{},
          branches: %{"master" => %{}},
          trees: %{},
          commits: 0,
          master: "master-0",
          masters: 0,
          # The files and the Card of each commit of master, by its number (conductor#777).
          master_log: %{}
        })
      )

  @doc "The state with the Board's columns renumbered: the same titles, with the ids `first`, `first + 1` and on."
  @spec renumber_columns(map(), pos_integer()) :: map()
  def renumber_columns(state, first),
    do: %{
      state
      | columns: Enum.with_index(@columns, fn {_id, title}, i -> {first + i, title} end)
    }

  @doc "The state with a new column titled `title` after the last column of the Board, with the next id."
  @spec add_column(map(), String.t()) :: map()
  def add_column(state, title) do
    {last, _title} = List.last(state.columns)
    %{state | columns: state.columns ++ [{last + 1, title}]}
  end

  @doc "The state with the Card on another project of the organization, titled `title`, and in no column of the Board."
  @spec put_other_project(map(), String.t(), String.t()) :: map()
  def put_other_project(state, card, title) do
    {repo, number} = parse(card)

    state
    |> put_column(card, nil)
    |> put_in([:repos, repo, :issues, number, :other_project], title)
  end

  @doc """
  The state with the Card in the column titled `column`, or in no column of the Board for nil, moved by the account
  `by`. Gitea writes a `project_board` item for a move into a column, and a `project` item for an issue that leaves
  the project.
  """
  @spec put_column(map(), String.t(), String.t() | nil, String.t()) :: map()
  def put_column(state, card, column, by \\ @owner) do
    {repo, number} = parse(card)
    type = if column, do: "project_board", else: "project"

    update_in(state, [:repos, repo, :issues, number], fn issue ->
      move = %{type: type, by: by, comments: length(issue.comments)}
      %{issue | column: column, moves: issue.moves ++ [move]}
    end)
  end

  @doc "The state with the Card's text `body`."
  @spec put_body(map(), String.t(), String.t()) :: map()
  def put_body(state, card, body) do
    {repo, number} = parse(card)

    state
    |> put_in([:repos, repo, :issues, number, :body], body)
  end

  @doc "The state with the Card filed at `at` with the text `body` (conductor#596)."
  @spec put_filed(map(), String.t(), String.t(), DateTime.t()) :: map()
  def put_filed(state, card, body, at) do
    {repo, number} = parse(card)
    state |> put_body(card, body) |> put_in([:repos, repo, :issues, number, :created_at], at)
  end

  @doc "The state with the label `name` on the Card, which the Owner adds."
  @spec put_label(map(), String.t(), String.t()) :: map()
  def put_label(state, card, name) do
    {repo, number} = parse(card)

    state
    |> update_in(
      [:repos, repo, :issues, number],
      &relabel(&1, Enum.uniq(&1.labels ++ [name]), @owner)
    )
  end

  @doc """
  The state with the label `from` named `to` on every Card of the Card's repo. Gitea keeps the id of the label, so the
  older items of each timeline name it `to` too (conductor#759).
  """
  @spec rename_label(map(), String.t(), String.t(), String.t()) :: map()
  def rename_label(state, card, from, to) do
    {repo, _number} = parse(card)
    name = &if(&1 == from, do: to, else: &1)

    update_in(state, [:repos, repo, :issues], fn issues ->
      Map.new(issues, fn {number, issue} -> {number, rename_labels(issue, name)} end)
    end)
  end

  defp rename_labels(issue, name) do
    moves = Enum.map(issue.moves, &Map.replace(&1, :label, name.(&1[:label])))
    %{issue | labels: Enum.map(issue.labels, name), moves: moves}
  end

  # The issue with the labels `labels`, set by the account `by`: Gitea writes one timeline item for each label that
  # comes, with the body "1", and one for each label that goes, with an empty body (conductor#759).
  defp relabel(issue, labels, by) do
    items =
      for {names, body} <- [{labels -- issue.labels, "1"}, {issue.labels -- labels, ""}],
          name <- names,
          do: %{type: "label", by: by, comments: length(issue.comments), label: name, body: body}

    %{issue | labels: labels, moves: issue.moves ++ items}
  end

  @doc """
  The state with a new open pull request of the Card, at `head`, that changes `files`. It has the next number. The
  options:

  - `body`: default `Closes #<n>` and one more line.
  - `branch`: default `feature/<n>-work`.
  - `at`: the time Gitea saw it open (conductor#533). Default the time of the call, as Gitea stamps it.

  The twin links it to the Card by Gitea's rule (`link/3`).
  """
  @spec open_pull(map(), String.t(), String.t(), [String.t()], keyword()) :: map()
  def open_pull(state, card, head, files \\ [], options \\ []) do
    {repo, card_number} = parse(card)
    number = state.repos[repo].next + 1
    body = Keyword.get(options, :body, "Closes ##{card_number}\n\nThe Engineer's pull request.")

    pull = %{
      number: number,
      card: card,
      head: head,
      ref: Keyword.get(options, :branch, "feature/#{card_number}-work"),
      body: body,
      link: link(body, state.org, card),
      state: "open",
      merged: false,
      # Who merged it (conductor#94): the Owner on the twin, or the account of the Adapter's tokens through the API.
      merged_by: nil,
      # The time Gitea merged it (conductor#537); nil before the merge.
      merged_at: nil,
      files: files,
      diff: "",
      # The branch starts from the newest master, with no conflict (conductor#49).
      merge_base: state.repos[repo].master,
      # The merge base that Gitea stores and answers, when it is older than the true `merge_base` (conductor#495).
      stored_base: nil,
      conflict: false,
      # The time Gitea saw the pull request open, and the time of each later push to its branch (conductor#533).
      created_at: Keyword.get_lazy(options, :at, &now/0),
      pushes: [],
      # The commit that opened the pull request, the first of its commits (conductor#544).
      first_commit: head
    }

    state
    |> put_in([:repos, repo, :next], number)
    |> put_in([:repos, repo, :pulls, number], pull)
  end

  @doc "The state with `diff` as the diff of the Card's newest pull request (conductor#165)."
  @spec put_diff(map(), String.t(), String.t()) :: map()
  def put_diff(state, card, diff), do: update_newest_pull(state, card, &%{&1 | diff: diff})

  @doc """
  The state with `head` as the newest commit of the Card's newest pull request, whose diff is now `diff`. Gitea writes
  a `pull_push` item of the push at `at` (conductor#533).
  """
  @spec push(map(), String.t(), String.t(), String.t(), DateTime.t()) :: map()
  def push(state, card, head, diff, at \\ now()),
    do:
      update_newest_pull(
        state,
        card,
        &%{&1 | head: head, diff: diff, pushes: &1.pushes ++ [{head, at}]}
      )

  # Gitea stamps each pull request and each push with its own clock.
  defp now, do: DateTime.truncate(DateTime.utc_now(), :second)

  @doc "The state with a comment `body` on the Card that the account `author` wrote at `at`."
  @spec put_comment(map(), String.t(), String.t(), String.t(), DateTime.t()) :: map()
  def put_comment(state, card, body, author, at) do
    {repo, number} = parse(card)

    state
    |> update_in(
      [:repos, repo, :issues, number, :comments],
      &(&1 ++ [%{body: body, author: author, created_at: at, at: at}])
    )
  end

  @doc """
  The state with `body` as the new text of the comment `id` of the Card, edited at `at` (conductor#760): Gitea keeps
  the account and the place of an edited comment, and stamps the time of the edit as `updated_at`.
  """
  @spec edit_comment(map(), String.t(), pos_integer(), String.t(), DateTime.t()) :: map()
  def edit_comment(state, card, id, body, at) do
    {repo, number} = parse(card)

    update_in(
      state,
      [:repos, repo, :issues, number, :comments, Access.at!(id - 1)],
      &%{&1 | body: body, at: at}
    )
  end

  defp update_newest_pull(state, card, fun) do
    {repo, _number} = parse(card)
    update_in(state, [:repos, repo, :pulls, newest_pull(state, card).number], fun)
  end

  @doc """
  The state with `body` as the body of the Card's newest pull request. Gitea links it again by its rule, and an edit
  that removes the close keyword sets a `closes` link to `neutered`.
  """
  @spec put_pull_body(map(), String.t(), String.t()) :: map()
  def put_pull_body(state, card, body) do
    {repo, _number} = parse(card)
    pull = newest_pull(state, card)

    link =
      case {pull.link, link(body, state.org, card)} do
        {"closes", nil} -> "neutered"
        {old, nil} -> old
        {_old, new} -> new
      end

    put_in(state, [:repos, repo, :pulls, pull.number], %{pull | body: body, link: link})
  end

  # Gitea's rule (modules/references/references.go): a close keyword, in any case, with an optional colon, then `#<n>`
  # for an issue of the pull request's own repo, or `<owner>/<repo>#<n>`, on any line. A body that closes the Card
  # gives `closes`; any other body gives no link. `<repo>#<n>` is no reference to Gitea.
  @close ~r/(?:^|[\s(\[])(?:close|closes|closed|fix|fixes|fixed|resolve|resolves|resolved):?\s+(?:([\w.-]+\/[\w.-]+))?#(\d+)(?!\w)/im

  defp link(body, org, card) do
    {repo, number} = parse(card)

    closes? =
      Enum.any?(Regex.scan(@close, body), fn [_all, owner_repo, n] ->
        owner_repo in ["", "#{org}/#{repo}"] and n == "#{number}"
      end)

    if closes?, do: "closes"
  end

  @doc """
  The state with CI result `ci` on the newest commit of the Card's newest pull request, reported at `at` (conductor#537).
  Default the time of the call, as Gitea stamps it.
  """
  @spec put_ci(map(), String.t(), String.t(), DateTime.t() | nil) :: map()
  def put_ci(state, card, ci, at \\ nil) do
    {repo, _number} = parse(card)
    head = newest_pull(state, card).head

    state
    |> put_in([:repos, repo, :statuses, head], ci)
    |> put_in([:repos, repo, :ci_times, head], at || now())
  end

  @doc """
  The state with a new commit on master of the Card's repo, as a merge of another Card makes it (conductor#49): each
  open pull request of the repo is behind master now. The commit changes `files`, and the merge of the Card `from` made
  it, nil for a push (conductor#777).
  """
  @spec move_master(map(), String.t(), [String.t()], String.t() | nil) :: map()
  def move_master(state, card, files, from) do
    {repo, _number} = parse(card)
    state = move_repo_master(state, repo)
    put_in(state, [:repos, repo, :master_log, state.repos[repo].masters], {files, from})
  end

  @doc "The newest commit of master of `repo` (conductor#777)."
  @spec master(map(), String.t()) :: String.t()
  def master(state, repo), do: state.repos[repo].master

  @doc "The state with the commit status `status` posted on the commit `sha` of `repo` (conductor#777)."
  @spec post_on(map(), String.t(), String.t(), map()) :: map()
  def post_on(state, repo, sha, status), do: put_posted(state, repo, sha, status)

  @doc """
  The answer to a merge that another merge passes in between (conductor#308), and the state after it: master of `repo`
  gets a new commit after the caller read the pull request and before its merge, so Gitea refuses the merge, and the
  pull request is behind master now. The words are those of Gitea's 409 to the merge jobs 1629, 1641 and 1709 of
  Mon 2026-12-07, as card 308 quotes them; no cassette holds that race.
  """
  @spec race(map(), String.t()) :: {{409, map()}, map()}
  def race(state, repo) do
    message =
      "PushRejected: The head branch is behind the base branch: cannot lock ref 'refs/heads/master'"

    {{409, %{"message" => message, "url" => "/api/swagger"}}, move_repo_master(state, repo)}
  end

  defp move_repo_master(state, repo) do
    n = state.repos[repo].masters + 1

    state
    |> put_in([:repos, repo, :masters], n)
    |> put_in([:repos, repo, :master], "master-#{n}")
  end

  @doc "The state with master changing the same lines as the Card's newest pull request, so Gitea cannot update it."
  @spec put_conflict(map(), String.t()) :: map()
  def put_conflict(state, card), do: update_newest_pull(state, card, &%{&1 | conflict: true})

  @doc """
  The state with `head` as the newest commit of the Card's newest pull request, after the Engineer merged the newest
  master into it and fixed each conflict (conductor#49).
  """
  @spec merge_master(map(), String.t(), String.t()) :: map()
  def merge_master(state, card, head) do
    {repo, _number} = parse(card)
    master = state.repos[repo].master

    update_newest_pull(
      state,
      card,
      &%{
        &1
        | head: head,
          merge_base: master,
          stored_base: nil,
          conflict: false,
          pushes: &1.pushes ++ [{head, now()}]
      }
    )
  end

  @doc """
  The state in which Gitea has not yet stored the true merge base of the Card's newest pull request (conductor#495):
  its read answers an older merge base, while the branch holds the newest master. Gitea's compare API still answers the
  truth.
  """
  @spec put_stale_merge_base(map(), String.t()) :: map()
  def put_stale_merge_base(state, card),
    do: update_newest_pull(state, card, &%{&1 | stored_base: "stale-#{&1.merge_base}"})

  @doc """
  The state with the Card's newest pull request merged at `at` (conductor#537). Default the time of the call, as Gitea
  stamps it.
  """
  @spec merge_newest(map(), String.t(), DateTime.t() | nil) :: map()
  def merge_newest(state, card, at \\ nil) do
    {repo, _number} = parse(card)
    merge_pull(state, repo, newest_pull(state, card), @owner, at)
  end

  @doc """
  The commit that the merge of `pull` made on master (conductor#514): `merge-<head>` once it is merged, nil before.
  """
  @spec merge_commit(map()) :: String.t() | nil
  def merge_commit(%{merged: true, head: head}), do: "merge-" <> head
  def merge_commit(_pull), do: nil

  @doc "The state with `log` as the log of the twin's one CI job in the Card's repo (conductor#674)."
  @spec put_job_log(map(), String.t(), String.t()) :: map()
  def put_job_log(state, card, log) do
    {repo, _number} = parse(card)
    put_in(state, [:repos, repo, :job_log], log)
  end

  @doc "The state with one more failed CI job in run 1 of the Card's repo: its id `job` and its `log` (conductor#737)."
  @spec put_failed_job(map(), String.t(), pos_integer(), String.t()) :: map()
  def put_failed_job(state, card, job, log) do
    {repo, _number} = parse(card)
    put_in(state, [:repos, repo, :more_logs, to_string(job)], log)
  end

  @doc "The state with the run `run` of CI in `repo`, a run of Gitea's list, whose jobs are `jobs` (conductor#670)."
  @spec put_ci_run(map(), String.t(), map(), [map()]) :: map()
  def put_ci_run(state, repo, run, jobs),
    do: state |> put_repo(repo) |> put_in([:repos, repo, :ci_runs, run["id"]], {run, jobs})

  @doc "How many times Conductor read the log of a CI job in the Card's repo (conductor#674)."
  @spec log_reads(map(), String.t()) :: non_neg_integer()
  def log_reads(state, card) do
    {repo, _number} = parse(card)
    state.repos[repo].log_reads
  end

  @doc """
  The state with the commit status `status` (`context`, `status`, `description`, `target_url`) posted on the merge
  commit of the Card's newest pull request, as a CI job of master or the smoke test of `dendral infra apply` posts it
  (conductor#514).
  """
  @spec post_merge_status(map(), String.t(), map()) :: map()
  def post_merge_status(state, card, status) do
    {repo, _number} = parse(card)
    put_posted(state, repo, merge_commit(newest_pull(state, card)), status)
  end

  @doc """
  The newest posted state of each status context on the merge commit of the Card's newest pull request, such as
  `%{"conductor/Shipped" => "pending"}` (conductor#514).
  """
  @spec merge_statuses(map(), String.t()) :: %{String.t() => String.t()}
  def merge_statuses(state, card) do
    {repo, _number} = parse(card)
    posted = Map.get(state.repos[repo].posted, merge_commit(newest_pull(state, card)), %{})
    Map.new(posted, fn {context, status} -> {context, status["status"]} end)
  end

  @doc "The state with the Card's newest pull request closed with no merge."
  @spec close_newest(map(), String.t()) :: map()
  def close_newest(state, card) do
    {repo, _number} = parse(card)
    put_in(state, [:repos, repo, :pulls, newest_pull(state, card).number, :state], "closed")
  end

  @doc "The state with the Card `card` depending on the Card `blocker`: `card` waits on it."
  @spec put_blocker(map(), String.t(), String.t()) :: map()
  def put_blocker(state, card, blocker) do
    {repo, number} = parse(card)
    update_in(state, [:repos, repo, :issues, number, :blockers], &Enum.uniq(&1 ++ [blocker]))
  end

  defp write_blocker(state, route, {repo, number}, issue, blocker) do
    linked? = blocker in issue.blockers

    case {route, linked?} do
      {:link_blocker, false} ->
        state = put_blocker(state, "#{repo}##{number}", blocker)
        {{201, issue_json(state, repo, state.repos[repo].issues[number])}, state}

      {:unlink_blocker, true} ->
        state =
          update_in(state, [:repos, repo, :issues, number, :blockers], &List.delete(&1, blocker))

        {{200, issue_json(state, repo, state.repos[repo].issues[number])}, state}

      _no_change ->
        {{500, %{"message" => "the dependency of #{repo}##{number} on #{blocker} cannot change"}},
         state}
    end
  end

  @doc """
  The state with the milestone titled `title` of `repo`. When the repo lacks it, it makes it, open and with no
  description, with the next id of the repo's milestones (conductor#302, conductor#425).
  """
  @spec add_milestone(map(), String.t(), String.t()) :: map()
  def add_milestone(state, repo, title),
    do:
      state
      |> put_repo(repo)
      |> update_in(
        [:repos, repo, :milestones],
        &Map.put_new(&1, title, %{id: map_size(&1) + 1, description: "", state: "open"})
      )

  @doc "The state with the open milestone `title` of `repo` with the id `id`, which holds `cards` (conductor#797)."
  @spec hold_milestone(map(), String.t(), pos_integer(), String.t(), [String.t()]) :: map()
  def hold_milestone(state, repo, id, title, cards) do
    state =
      state |> add_milestone(repo, title) |> put_in([:repos, repo, :milestones, title, :id], id)

    Enum.reduce(cards, state, &put_milestone(&2, &1, title))
  end

  @doc "The state with the milestone `from` of `repo` titled `to`: Gitea updates none of its Cards (conductor#797)."
  @spec rename_milestone(map(), String.t(), String.t(), String.t()) :: map()
  def rename_milestone(state, repo, from, to) do
    {held, milestones} = Map.pop!(state.repos[repo].milestones, from)

    issues =
      Map.new(state.repos[repo].issues, fn {n, issue} ->
        {n, if(issue.milestone == from, do: %{issue | milestone: to}, else: issue)}
      end)

    r = %{state.repos[repo] | milestones: Map.put(milestones, to, held), issues: issues}
    put_in(state, [:repos, repo], r)
  end

  @doc """
  The state with the Card in the milestone titled `title` of its repo. The first Card of a milestone makes it
  (conductor#302).
  """
  @spec put_milestone(map(), String.t(), String.t()) :: map()
  def put_milestone(state, card, title) do
    {repo, number} = parse(card)

    state
    |> add_milestone(repo, title)
    |> put_in([:repos, repo, :issues, number, :milestone], title)
  end

  @doc "The state with `description` as the description of the milestone titled `title` of `repo` (conductor#425)."
  @spec describe_milestone(map(), String.t(), String.t(), String.t()) :: map()
  def describe_milestone(state, repo, title, description),
    do:
      state
      |> add_milestone(repo, title)
      |> put_in([:repos, repo, :milestones, title, :description], description)

  @doc """
  The state with the milestone titled `title` of `repo` in the state `wanted`, `"open"` or `"closed"`: a close stamps
  `at` as the time of its close, and an open clears it (conductor#499).
  """
  @spec set_milestone_state(map(), String.t(), String.t(), String.t(), term()) :: map()
  def set_milestone_state(state, repo, title, wanted, at),
    do:
      update_in(state, [:repos, repo, :milestones, title], fn m ->
        Map.merge(m, %{state: wanted, closed_at: if(wanted == "closed", do: at)})
      end)

  @doc "The milestone titled `title` of `repo`: its id, its description and its state; nil for none."
  @spec milestone(map(), String.t(), String.t()) :: map() | nil
  def milestone(state, repo, title), do: get_in(state, [:repos, repo, :milestones, title])

  @doc "The state with the Card's issue closed."
  @spec close(map(), String.t()) :: map()
  def close(state, card) do
    {repo, number} = parse(card)
    put_in(state, [:repos, repo, :issues, number, :state], "closed")
  end

  @doc """
  The state with a new commit on master of `repo` that writes `text` to the file at `path`. It makes the repository
  when the state lacks it, such as dendral/guides.
  """
  @spec commit_file(map(), String.t(), String.t(), String.t()) :: map()
  def commit_file(state, repo, path, text) do
    {commit, state} = state |> put_repo(repo) |> next_commit(repo)
    file = %{text: text, sha: blob_sha(text), commit: commit}
    put_in(state, [:repos, repo, :branches, "master", path], file)
  end

  @doc """
  The state with the commit `sha` of `repo` holding `files`, a map of each path to its text (conductor#198). The
  archive of that commit holds those files only. It makes the repository when the state lacks it.
  """
  @spec put_tree(map(), String.t(), String.t(), %{String.t() => String.t()}) :: map()
  def put_tree(state, repo, sha, files),
    do: state |> put_repo(repo) |> put_in([:repos, repo, :trees, sha], files)

  @doc "The text of the file at `path` on `branch` of `repo`, or nil when it has none."
  @spec file(map(), String.t(), String.t(), String.t()) :: String.t() | nil
  def file(state, repo, branch, path) do
    case branch(state, repo, branch)[path] do
      nil -> nil
      file -> file.text
    end
  end

  @doc "The files of `branch` of `repo`, each with its text, blob and commit, or nil when the repo lacks the branch."
  @spec branch(map(), String.t(), String.t()) :: map() | nil
  def branch(state, repo, branch), do: state.repos[repo].branches[branch]

  @doc "Every pull request of `repo`, open or closed, oldest first."
  @spec pulls(map(), String.t()) :: [map()]
  def pulls(state, repo), do: state.repos[repo].pulls |> Map.values() |> Enum.sort_by(& &1.number)

  @doc "The state with one failure on demand for the next call of `route` about the Card."
  @spec put_fault(map(), String.t(), atom(), term()) :: map()
  def put_fault(state, card, route, kind) do
    {repo, _number} = parse(card)
    put_in(state, [:faults, {repo, route}], kind)
  end

  @doc "The state with one failure on demand for the next call of `route` about the whole Board, such as `:column_issues`."
  @spec put_board_fault(map(), atom(), term()) :: map()
  def put_board_fault(state, route, kind), do: put_in(state, [:faults, {nil, route}], kind)

  @doc "The failure on demand for this call of `route` in `repo`, removed from the state: `{kind | nil, new_state}`."
  @spec pop_fault(map(), String.t() | nil, atom()) :: {term(), map()}
  def pop_fault(state, repo, route) do
    {fault, faults} = Map.pop(state.faults, {repo, route})

    case use_fault(fault) do
      {kind, nil} -> {kind, %{state | faults: faults}}
      {kind, rest} -> {kind, %{state | faults: Map.put(faults, {repo, route}, rest)}}
    end
  end

  # The answer of one call to a failure on demand, and the failure that waits for the next call, or nil
  # (conductor#495): `{:times, n, kind}` fails the next `n` calls, `{:after, n, kind}` fails the call after `n` calls.
  defp use_fault({:times, n, kind}) when n > 1, do: {kind, {:times, n - 1, kind}}
  defp use_fault({:times, 1, kind}), do: {kind, nil}
  defp use_fault({:after, n, kind}) when n > 0, do: {nil, {:after, n - 1, kind}}
  defp use_fault({:after, 0, kind}), do: {kind, nil}
  defp use_fault(kind), do: {kind, nil}

  @doc "The failure on demand that waits for the next call of `route` about the Card, or nil."
  @spec fault(map(), String.t(), atom()) :: term()
  def fault(state, card, route) do
    {repo, _number} = parse(card)
    state.faults[{repo, route}]
  end

  @doc "The repository that a call of `route` with `params` is about, or nil for a call about the whole Board."
  @spec repo_of(map(), atom(), map()) :: String.t() | nil
  def repo_of(state, route, %{"issue" => id}) when route in [:move, :add],
    do: Enum.find_value(state.repos, fn {repo, r} -> issue_by_id(r, id) && repo end)

  def repo_of(_state, _route, params), do: params["repo"]

  @doc "The Card's issue."
  @spec issue(map(), String.t()) :: map()
  def issue(state, card) do
    {repo, number} = parse(card)
    state.repos[repo].issues[number]
  end

  @doc """
  The newest posted state of each status context on the newest commit of the Card's newest pull request, such as
  `%{"conductor/CIGreen" => "failure"}` (conductor#54).
  """
  @spec statuses(map(), String.t()) :: %{String.t() => String.t()}
  def statuses(state, card), do: posted(state, card, "status")

  @doc """
  The state with the commit status `status` (`context`, `status`, `description`, `target_url`) posted on the newest
  commit of the Card's newest pull request, as a person, a script or Conductor posts it (conductor#54).
  """
  @spec post_status(map(), String.t(), map()) :: map()
  def post_status(state, card, status) do
    {repo, _number} = parse(card)
    put_posted(state, repo, newest_pull(state, card).head, status)
  end

  # The newest post of a context replaces the older one, as Gitea shows it.
  defp put_posted(state, repo, sha, %{"context" => context} = status) do
    state
    |> update_in([:repos, repo, :posted], fn posted ->
      Map.update(posted, sha, %{context => status}, &Map.put(&1, context, status))
    end)
    |> update_in([:repos, repo, :posts], &(&1 + 1))
  end

  @doc """
  The description of each status context on the newest commit of the Card's newest pull request, such as
  `%{"conductor/CIGreen" => "fail"}` (conductor#54).
  """
  @spec descriptions(map(), String.t()) :: %{String.t() => String.t()}
  def descriptions(state, card), do: posted(state, card, "description")

  # The field `field` of the newest post of each status context on the newest commit of the Card's newest pull request.
  defp posted(state, card, field) do
    {repo, _number} = parse(card)
    posted = Map.get(state.repos[repo].posted, newest_pull(state, card).head, %{})
    Map.new(posted, fn {context, status} -> {context, status[field]} end)
  end

  @doc "The number of commit statuses posted on the Card's repo, on any commit (conductor#54)."
  @spec status_posts(map(), String.t()) :: non_neg_integer()
  def status_posts(state, card) do
    {repo, _number} = parse(card)
    state.repos[repo].posts
  end

  @doc "The Card's newest pull request, or nil."
  @spec newest_pull(map(), String.t()) :: map() | nil
  def newest_pull(state, card) do
    {repo, _number} = parse(card)

    state.repos[repo].pulls
    |> Map.values()
    |> Enum.filter(&(&1.card == card))
    |> Enum.max_by(& &1.number, fn -> nil end)
  end

  @doc """
  The answer to one call: `route` and the `params` of its path (`Conductor.Adapters.GitHost.Gitea.Twin.Router.route/2`), with its
  query and JSON body merged into `params`. Gives `{{status, json}, new_state}`.
  """
  @spec answer(map(), atom(), map()) :: {{pos_integer(), term()}, map()}
  def answer(state, :user, _params), do: {{200, %{"login" => @login, "id" => 1}}, state}

  # Gitea's search of the issues of every repo of `owner`, oldest repo first and the newest issue first. `since` keeps
  # the issues that changed in its second or later (conductor#797).
  # With `type: pulls`, the search gives the pull requests instead, each with its merge time in `pull_request`
  # (conductor#581). The twin keeps no time of an edit of a pull request, so it ignores `since`.
  def answer(state, :search_issues, %{"owner" => owner, "type" => "pulls"} = params)
      when owner == state.org,
      do: {{200, page(searched_pulls(state, params), params)}, state}

  def answer(state, :search_issues, %{"owner" => owner} = params) when owner == state.org,
    do: {{200, page(searched(state, params), params)}, state}

  def answer(state, :search_issues, params), do: {{200, page([], params)}, state}

  def answer(state, route, %{"org" => org} = params) when org == state.org,
    do: org_answer(state, route, params)

  def answer(state, _route, _params), do: {@not_found, state}

  defp org_answer(state, :projects, params),
    do: {{200, page([project(state)], params)}, state}

  # Gitea lists the repos of the org by their name (conductor#485).
  defp org_answer(state, :org_repos, params) do
    repos =
      for repo <- state.repos |> Map.keys() |> Enum.sort(),
          do: %{
            "name" => repo,
            "full_name" => "#{state.org}/#{repo}",
            "has_issues" => true,
            "has_actions" => true,
            "default_branch" => "master"
          }

    {{200, page(repos, params)}, state}
  end

  defp org_answer(state, route, %{"project" => project} = params)
       when route in [:columns, :column_issues, :move, :add] do
    if project == "#{@project_id}",
      do: board_answer(state, route, params),
      else: {@not_found, state}
  end

  defp org_answer(state, route, %{"repo" => repo} = params) do
    case state.repos[repo] do
      nil -> {@not_found, state}
      r -> repo_answer(state, route, repo, r, params)
    end
  end

  defp board_answer(state, :columns, params),
    do: {{200, page(Enum.map(Enum.with_index(state.columns, 1), &column_json/1), params)}, state}

  defp board_answer(state, :column_issues, %{"column" => column} = params) do
    case List.keyfind(state.columns, String.to_integer(column), 0) do
      nil -> {@not_found, state}
      {_id, title} -> {{200, page(issues_in(state, title), params)}, state}
    end
  end

  defp board_answer(state, :move, %{"issue" => id, "column_id" => column_id}) do
    with {_id, title} <- List.keyfind(state.columns, column_id, 0),
         repo when repo != nil <- repo_of(state, :move, %{"issue" => id}) do
      %{number: number} = issue_by_id(state.repos[repo], id)
      {{204, ""}, put_column(state, "#{repo}##{number}", title, @login)}
    else
      nil -> {@not_found, state}
    end
  end

  # Gitea puts the issue in the column; the add answers 201 with no body.
  defp board_answer(state, :add, %{"issue" => id, "column" => column}) do
    with {_id, title} <- List.keyfind(state.columns, String.to_integer(column), 0),
         repo when repo != nil <- repo_of(state, :add, %{"issue" => id}) do
      %{number: number} = issue_by_id(state.repos[repo], id)
      {{201, ""}, put_column(state, "#{repo}##{number}", title, @login)}
    else
      nil -> {@not_found, state}
    end
  end

  defp repo_answer(state, :labels, repo, r, %{"number" => n, "labels" => names}) do
    case r.issues[String.to_integer(n)] do
      nil ->
        {@not_found, state}

      issue ->
        labels = Enum.uniq(issue.labels ++ names)
        issue = relabel(issue, labels, @login)
        state = put_in(state, [:repos, repo, :issues, issue.number], issue)
        {{200, Enum.map(labels, &label_json(state, repo, &1))}, state}
    end
  end

  # Gitea removes a label of an issue by the label's id, and answers 204 with no body.
  defp repo_answer(state, :remove_label, repo, r, %{"number" => n, "id" => id}) do
    case r.issues[String.to_integer(n)] do
      nil ->
        {@not_found, state}

      issue ->
        labels = Enum.reject(issue.labels, &(label_id(&1) == String.to_integer(id)))
        issue = relabel(issue, labels, @login)
        {{204, ""}, put_in(state, [:repos, repo, :issues, issue.number], issue)}
    end
  end

  # Gitea finds the milestone by its id, and else by its title, and counts its open and its closed issues
  # (conductor#302).
  defp repo_answer(state, :milestone, _repo, r, %{"id" => id}),
    do: with_milestone(state, r, id, &{{200, milestone_json(r, &1)}, state})

  # Gitea lists the milestones of the repo in the state that `state` names, open by default, by their id
  # (conductor#485).
  defp repo_answer(state, :milestones, _repo, r, params) do
    wanted = Map.get(params, "state", "open")

    milestones =
      for {title, m} <- Enum.sort_by(r.milestones, fn {_title, m} -> m.id end),
          wanted == "all" or m.state == wanted,
          do: milestone_json(r, title)

    {{200, page(milestones, params)}, state}
  end

  # Gitea's edit of a milestone sets its state, and answers 200 with the milestone (conductor#425). A close stamps the
  # time of the close (conductor#499); the twin's clock is the fixed time of its other stamps.
  defp repo_answer(state, :edit_milestone, repo, r, %{"id" => id} = params) do
    with_milestone(state, r, id, fn title ->
      wanted = Map.get(params, "state", r.milestones[title].state)
      state = set_milestone_state(state, repo, title, wanted, ~U[2026-12-01 00:00:00Z])
      {{200, milestone_json(state.repos[repo], title)}, state}
    end)
  end

  defp repo_answer(state, :dependencies, _repo, r, %{"number" => n} = params) do
    case r.issues[String.to_integer(n)] do
      nil ->
        {@not_found, state}

      issue ->
        blockers =
          for blocker <- issue.blockers do
            {blocker_repo, number} = parse(blocker)
            issue_json(state, blocker_repo, state.repos[blocker_repo].issues[number])
          end

        {{200, page(blockers, params)}, state}
    end
  end

  # Gitea answers 201 with the Card's issue for a new dependency, and HTTP 500 for one that exists already
  # (harness#382). The twin answers an unlink of a pair that is not linked with HTTP 500 too, and 200 with the Card's
  # issue for an unlink that removes one (conductor#338). A blocker of no issue of the twin's org is 404.
  defp repo_answer(state, route, repo, r, %{"number" => n} = params)
       when route in [:link_blocker, :unlink_blocker] do
    number = String.to_integer(n)
    %{"owner" => owner, "repo" => blocker_repo, "index" => index} = params["request_body"]
    blocker = "#{blocker_repo}##{index}"

    with %{} = issue <- r.issues[number],
         true <- owner == state.org,
         %{} <- get_in(state, [:repos, blocker_repo, :issues, index]) do
      write_blocker(state, route, {repo, number}, issue, blocker)
    else
      _missing -> {@not_found, state}
    end
  end

  # Gitea gives the text in base64, with a line end after each 60 signs, and the commit that last changed the file. A
  # ref may name a branch, or a commit whose files a test set (`put_tree/4`, conductor#201).
  # A folder gives the list of its files, each with no content, as Gitea lists `.gitea/workflows` (conductor#122).
  defp repo_answer(state, :contents, _repo, r, %{"path" => path} = params) do
    ref = Map.get(params, "ref", "master")

    case {ref_file(r, ref, path), ref_folder(r, ref, path)} do
      {nil, []} ->
        {{404, %{"message" => "object does not exist [id: , rel_path: #{path}]"}}, state}

      {nil, files} ->
        {{200, files}, state}

      {file, _files} ->
        content = file.text |> Base.encode64() |> String.graphemes() |> Enum.chunk_every(60)

        {{200,
          %{
            "name" => Path.basename(path),
            "path" => path,
            "type" => "file",
            "encoding" => "base64",
            "content" => Enum.map_join(content, "\n", &Enum.join/1),
            "sha" => file.sha,
            "last_commit_sha" => file.commit
          }}, state}
    end
  end

  # POST creates a file that the branch lacks; PUT changes a file and names its blob. Each writes on `branch`, or on
  # `new_branch` when the call names one, which the call makes from `branch`.
  defp repo_answer(state, route, repo, r, params) when route in [:create_file, :update_file] do
    base = r.branches[params["branch"]]

    case write_refusal(route, r, base, params) do
      nil -> write_file(state, route, repo, base, params)
      message -> {{422, %{"message" => message}}, state}
    end
  end

  # Gitea makes a branch from `old_ref_name`, or answers 409 when the branch exists.
  defp repo_answer(state, :create_branch, repo, r, %{"new_branch_name" => name} = params) do
    cond do
      Map.has_key?(r.branches, name) ->
        {{409, %{"message" => "The branch already exists."}}, state}

      base = r.branches[Map.get(params, "old_ref_name", "master")] ->
        {{201, %{"name" => name}}, put_in(state, [:repos, repo, :branches, name], base)}

      true ->
        {@not_found, state}
    end
  end

  # Gitea's timeline of an issue: here the `project_board` item of its add to the Board and of each move
  # (conductor#122), with its comments between them (conductor#740), then the `pull_ref` item of each pull request that
  # names the Card, with the link that Gitea set (`ref_action`) and the pull request as `ref_issue`. A pull request is
  # an issue too: its timeline holds a `pull_push` item of each push after its open (conductor#533).
  defp repo_answer(state, :timeline, repo, r, %{"number" => n} = params) do
    case r.pulls[String.to_integer(n)] do
      nil -> issue_timeline(state, repo, r, params)
      pull -> {{200, page(pull_push_json(pull), params)}, state}
    end
  end

  # Gitea's compare of two commits as `base...head` (conductor#495): `total_commits` counts the commits of `head` that
  # `base` lacks. The twin compares the head of a pull request with a commit of master: the count is the number of
  # master commits after the true merge base of the pull request.
  defp repo_answer(state, :compare, _repo, r, %{"basehead" => basehead}) do
    with [base, head] <- String.split(basehead, "...", parts: 2),
         %{merge_base: "master-" <> from} <- Enum.find(Map.values(r.pulls), &(&1.head == base)),
         "master-" <> to <- head do
      {{200, compare_json(r, String.to_integer(from), String.to_integer(to))}, state}
    else
      _unknown -> {@not_found, state}
    end
  end

  # The commits of master, the newest first, each with its first parent and the message of its merge (conductor#777). No
  # recording holds this answer: its form comes from the API description of Gitea 28.3.0 and from the messages of
  # the repo's own merge commits.
  defp repo_answer(state, :commits, _repo, r, %{"sha" => "master"} = params) do
    commits =
      for n <- r.masters..0//-1 do
        parents = if n > 0, do: [%{"sha" => "master-#{n - 1}"}], else: []
        {_files, from} = Map.get(r.master_log, n, {[], nil})
        message = master_message(n, from)
        %{"sha" => "master-#{n}", "parents" => parents, "commit" => %{"message" => message}}
      end

    {{200, page(commits, params)}, state}
  end

  defp repo_answer(state, :pull, repo, r, %{"number" => n}),
    do: with_item(state, r.pulls, n, &{{200, pull_json(state, repo, &1)}, state})

  # Gitea's edit of an issue answers 201 with the issue.
  defp repo_answer(state, :edit_issue, repo, r, %{"number" => n} = params) do
    with_item(state, r.issues, n, fn issue ->
      issue = %{issue | state: Map.get(params, "state", issue.state)}
      state = put_in(state, [:repos, repo, :issues, issue.number], issue)
      {{201, Map.put(issue_json(state, repo, issue), "body", issue.body)}, state}
    end)
  end

  defp repo_answer(state, :issue, repo, r, %{"number" => n}),
    do:
      with_item(
        state,
        r.issues,
        n,
        &{{200, Map.put(issue_json(state, repo, &1), "body", &1.body)}, state}
      )

  defp repo_answer(state, :comments, repo, r, %{"number" => n, "body" => body}) do
    case r.issues[String.to_integer(n)] do
      nil ->
        {@not_found, state}

      issue ->
        comments = issue.comments ++ [%{body: body, author: @login, created_at: now(), at: now()}]
        state = put_in(state, [:repos, repo, :issues, issue.number, :comments], comments)
        {{201, %{"id" => length(comments), "body" => body}}, state}
    end
  end

  # Gitea lists every comment of an issue, oldest first, each with the account that wrote it. A pull request is an
  # issue of its repo in Gitea, so its number lists its comments too: the twin's pull requests have none
  # (conductor#57).
  defp repo_answer(state, :issue_comments, _repo, r, %{"number" => n}) do
    number = String.to_integer(n)

    case r.issues[number] do
      nil when is_map_key(r.pulls, number) ->
        {{200, []}, state}

      nil ->
        {@not_found, state}

      issue ->
        {{200,
          for(
            {comment, id} <- Enum.with_index(issue.comments, 1),
            do: comment_json(comment, id)
          )}, state}
    end
  end

  # Gitea lists the comments of each issue of a repo in one list, the oldest first (conductor#596). It gives only
  # those that an account wrote or edited from `since` on.
  defp repo_answer(state, :repo_comments, _repo, r, params) do
    {:ok, since, _offset} = DateTime.from_iso8601(params["since"])

    comments =
      for issue <- Map.values(r.issues),
          comment <- issue.comments,
          DateTime.compare(comment.at, since) != :lt,
          do: comment

    comments =
      comments
      |> Enum.sort_by(& &1.created_at, DateTime)
      |> Enum.with_index(1)
      |> Enum.map(fn {comment, id} -> comment_json(comment, id) end)

    {{200, page(comments, params)}, state}
  end

  # Gitea gives the archive of a commit or a branch as a gzipped tar, each path under `<repo>/` (conductor#198).
  defp repo_answer(state, :archive, repo, r, %{"archive" => archive}) do
    ref = String.replace_suffix(archive, ".tar.gz", "")

    files =
      r.trees[ref] ||
        if branch = r.branches[ref], do: Map.new(branch, fn {path, file} -> {path, file.text} end)

    case files do
      nil -> {@not_found, state}
      files -> {{200, {:binary, tar_gz(repo, files)}}, state}
    end
  end

  # Gitea gives the diff of a pull request as plain text.
  defp repo_answer(state, :pull_diff, _repo, r, %{"file" => file}) do
    case r.pulls[file |> String.replace_suffix(".diff", "") |> String.to_integer()] do
      nil -> {@not_found, state}
      pull -> {{200, {:text, pull.diff}}, state}
    end
  end

  defp repo_answer(state, :pull_files, _repo, r, %{"number" => n} = params) do
    case r.pulls[String.to_integer(n)] do
      nil ->
        {@not_found, state}

      pull ->
        {{200, page(Enum.map(pull.files, &pull_file/1), params)}, state}
    end
  end

  defp repo_answer(state, :pulls, repo, r, params) do
    pulls =
      r.pulls
      |> Map.values()
      |> Enum.filter(&(&1.state == Map.get(params, "state", "open")))
      |> Enum.sort_by(& &1.number, :desc)

    {{200, page(Enum.map(pulls, &pull_json(state, repo, &1)), params)}, state}
  end

  # The commits of a pull request (conductor#544): the commit that opened it, then the commit of each push, each with
  # its first parent, the commit before it. Gitea lists them newest first. The parent of the first commit is the merge
  # base, which Gitea does not list.
  defp repo_answer(state, :pull_commits, _repo, r, %{"number" => n} = params) do
    case r.pulls[String.to_integer(n)] do
      nil ->
        {@not_found, state}

      pull ->
        heads = [pull.first_commit | for({head, _at} <- pull.pushes, do: head)]
        parents = [pull.merge_base | heads]

        commits =
          heads
          |> Enum.zip(parents)
          |> Enum.map(fn {sha, parent} -> %{"sha" => sha, "parents" => [%{"sha" => parent}]} end)
          |> Enum.reverse()

        {{200, page(commits, params)}, state}
    end
  end

  # The CI result as the one status of a Gitea Actions job, which links to its run, as Gitea writes it (conductor#103),
  # and the newest status of each context that Conductor posted (conductor#54). Gitea's combined state is the worst
  # state of them all, so a posted failure makes it `failure`.
  defp repo_answer(state, :status, repo, r, %{"org" => org, "sha" => sha}) do
    ci = Map.get(r.statuses, sha, "")
    at = r.ci_times |> Map.get(sha, ~U[2026-12-01 00:00:00Z]) |> DateTime.to_iso8601()

    statuses =
      if ci == "",
        do: [],
        else: [
          %{
            "context" => "PR QA / test (pull_request)",
            "status" => ci,
            "description" => "",
            "target_url" => "/#{org}/#{repo}/actions/runs/1/jobs/1",
            # Gitea stamps each status with the time of its write (conductor#537).
            "created_at" => at,
            "updated_at" => at
          }
        ]

    statuses = statuses ++ Map.values(Map.get(r.posted, sha, %{}))
    states = Enum.map(statuses, & &1["status"])
    combined = Enum.find(~w(error failure pending), ci, &(&1 in states))

    {{200,
      %{
        "state" => combined,
        "sha" => sha,
        "total_count" => length(statuses),
        "statuses" => statuses
      }}, state}
  end

  # The jobs of a run (conductor#341): the twin's CI is one job, id 1, of the run 1, which the status of `:status` links
  # to. The job failed when a commit of the repo has red CI. The run also holds each job of `put_failed_job/4`.
  defp repo_answer(state, :run_jobs, repo, r, %{"org" => org, "run" => "1"})
       when r.ci_runs == %{} do
    conclusion =
      if Enum.any?(Map.values(r.statuses), &(&1 in ~w(failure error))),
        do: "failure",
        else: "success"

    more = for {id, _log} <- r.more_logs, do: {String.to_integer(id), "failure"}

    jobs =
      for {id, conclusion} <- [{1, conclusion} | more],
          do: %{
            "id" => id,
            "run_id" => 1,
            "name" => "test",
            "status" => "completed",
            "conclusion" => conclusion,
            "html_url" => "/#{org}/#{repo}/actions/runs/1/jobs/#{id}"
          }

    {{200, %{"jobs" => jobs, "total_count" => length(jobs)}}, state}
  end

  # A run of `put_ci_run/4`, with its jobs (conductor#670).
  defp repo_answer(state, :run_jobs, _repo, r, %{"run" => id} = params) do
    case r.ci_runs[String.to_integer(id)] do
      nil ->
        {@not_found, state}

      {_run, jobs} ->
        {{200, %{"jobs" => page(jobs, params), "total_count" => length(jobs)}}, state}
    end
  end

  defp repo_answer(state, :repo_runs, _repo, r, params) do
    runs = for {_id, {run, _jobs}} <- Enum.sort_by(r.ci_runs, &elem(&1, 0), :desc), do: run
    {{200, %{"workflow_runs" => page(runs, params), "total_count" => length(runs)}}, state}
  end

  # The log of the twin's one job, as text, which the test can set (`put_job_log/3`); each read counts (conductor#674).
  defp repo_answer(state, :job_logs, repo, r, %{"job" => "1"}),
    do: {{200, {:text, r.job_log}}, put_in(state, [:repos, repo, :log_reads], r.log_reads + 1)}

  defp repo_answer(state, :job_logs, repo, r, %{"job" => job})
       when is_map_key(r.more_logs, job),
       do:
         {{200, {:text, r.more_logs[job]}},
          put_in(state, [:repos, repo, :log_reads], r.log_reads + 1)}

  defp repo_answer(state, :job_logs, _repo, _r, _params), do: {@not_found, state}

  # A commit status that Conductor posts (conductor#54): the newest post of a context replaces the older one, as Gitea
  # shows it. Gitea answers 201 with the status.
  defp repo_answer(state, :post_status, repo, _r, %{"sha" => sha} = params) do
    status = %{
      "context" => params["context"],
      "status" => params["state"],
      "description" => params["description"] || "",
      "target_url" => params["target_url"] || ""
    }

    state = put_posted(state, repo, sha, status)

    {{201, Map.merge(status, %{"id" => state.repos[repo].posts, "state" => params["state"]})},
     state}
  end

  # Gitea's merge form requires its merge style in `Do`.
  defp repo_answer(state, :merge, _repo, _r, params) when not is_map_key(params, "Do"),
    do: {{422, %{"message" => "[Do]: Required"}}, state}

  defp repo_answer(state, :merge, repo, r, %{"number" => n} = params) do
    case r.pulls[String.to_integer(n)] do
      nil ->
        {@not_found, state}

      # Gitea refuses a pull request that master conflicts with, in its own words
      # (test/cassettes/gitea_merge_behind.json, conductor#49).
      %{state: "open", conflict: true} ->
        {{405, %{"message" => "Please try again later", "url" => "/api/swagger"}}, state}

      %{state: "open"} = pull ->
        # Gitea refuses a merge at a commit that is no longer the newest (the head check).
        if pull.head == params["head_commit_id"],
          do: {{200, ""}, merge_pull(state, repo, pull, @login)},
          else: {{409, %{"message" => "head out of date"}}, state}

      _closed ->
        {{405, %{"message" => "The PR is closed"}}, state}
    end
  end

  # Gitea's update of a pull request's branch from master (conductor#49): a merge commit on the branch, or 409 when
  # master changed the same lines. The words of the 409 are Gitea's (test/cassettes/gitea_update_branch_conflict.json).
  defp repo_answer(state, :update_pull, repo, r, %{"number" => n}) do
    case r.pulls[String.to_integer(n)] do
      nil ->
        {@not_found, state}

      %{state: "open", conflict: true} ->
        {{409, %{"message" => "merge failed because of conflict", "url" => "/api/swagger"}},
         state}

      # Gitea answers 500 to an update with nothing to merge: the branch holds the newest master already
      # (conductor#495, the alerts of Dendral-Platform#880 and #897 on Wed 2026-12-16).
      %{state: "open", merge_base: base} when base == r.master ->
        {{500, %{"message" => "", "url" => "/api/swagger"}}, state}

      %{state: "open"} = pull ->
        r = %{r | commits: r.commits + 1}
        head = "update-#{r.commits}"
        pull = %{pull | head: head, merge_base: r.master, stored_base: nil}

        {{200, ""}, put_in(state, [:repos, repo], put_in(r, [:pulls, pull.number], pull))}

      _closed ->
        {{422, %{"message" => "The PR is closed"}}, state}
    end
  end

  # A changed file of a pull request; a renamed one is `{old, new}` (conductor#777).
  defp pull_file({old, new}),
    do: %{"filename" => new, "previous_filename" => old, "status" => "renamed"}

  defp pull_file(file), do: %{"filename" => file, "status" => "modified"}

  defp master_message(n, nil), do: "Commit #{n} of a person\n"

  defp master_message(n, card) do
    {_repo, number} = parse(card)

    "Merge pull request 'A title (#{card})' (##{1000 + n}) from engineer/#{number}-work into master\n\nReviewed.\n"
  end

  # Gitea's compare answer: the master commits after master-`from`, up to master-`to`, the newest first. Each has the
  # files that it changes, its first parent, and the commit of the branch that it merged. That commit is a merge of
  # master into the branch, so its files are older files of master, `test/old_master.exs` here (conductor#777). The
  # recordings hold no files. The API description of Gitea 28.3.0 gives the form. The Gitea tool of a session showed on
  # Sun 2026-12-27 that the real compare 1a3b0de4...9028dc12 lists such commits and files.
  defp compare_json(r, from, to) do
    commits =
      for n <- to..(from + 1)//-1, commit <- [:master, :branch] do
        {files, _from} = Map.get(r.master_log, n, {["lib/other.ex"], nil})
        compared(commit, n, files)
      end

    %{"total_commits" => length(commits), "commits" => commits}
  end

  defp compared(:master, n, files),
    do: %{
      "sha" => "master-#{n}",
      "parents" => [%{"sha" => "master-#{n - 1}"}, %{"sha" => "branch-#{n}"}],
      "files" => files && Enum.map(files, &%{"filename" => &1, "status" => "modified"})
    }

  defp compared(:branch, n, _files),
    do: %{
      "sha" => "branch-#{n}",
      "parents" => [],
      "files" => [%{"filename" => "test/old_master.exs", "status" => "modified"}]
    }

  # The state with `pull` merged. Gitea closes the Card that the pull request links with `closes`, and no other.
  defp merge_pull(state, repo, pull, by, at \\ nil) do
    state =
      put_in(state, [:repos, repo, :pulls, pull.number], %{
        pull
        | state: "closed",
          merged: true,
          merged_by: by,
          merged_at: at || now()
      })

    case pull do
      %{link: "closes", card: card} -> close(state, card)
      _unlinked -> state
    end
  end

  # Why Gitea refuses a write of a file, or nil when it takes it: a wrong branch, a create of a file that exists, or a
  # change that names another blob.
  defp write_refusal(route, r, base, params) do
    if base == nil or Map.has_key?(r.branches, params["new_branch"] || :none),
      do: "branch #{params["branch"]} or #{params["new_branch"]} is wrong",
      else: file_refusal(route, base[params["path"]], params)
  end

  defp file_refusal(:create_file, nil, _params), do: nil

  defp file_refusal(:create_file, _file, params),
    do: "repository file already exists [path: #{params["path"]}]"

  defp file_refusal(:update_file, %{sha: sha}, %{"sha" => sha}), do: nil

  defp file_refusal(:update_file, _file, params),
    do: "sha does not match [given: #{params["sha"]}]"

  # The state with `params["content"]` written to the file at `params["path"]` of `base`, on `new_branch` or `branch`.
  defp write_file(state, route, repo, base, %{"path" => path} = params) do
    {commit, state} = next_commit(state, repo)
    text = Base.decode64!(params["content"])
    written = %{text: text, sha: blob_sha(text), commit: commit}

    state =
      put_in(
        state,
        [:repos, repo, :branches, params["new_branch"] || params["branch"]],
        Map.put(base, path, written)
      )

    json = %{"content" => %{"path" => path, "sha" => written.sha}, "commit" => %{"sha" => commit}}
    {{if(route == :create_file, do: 201, else: 200), json}, state}
  end

  # A new commit of `repo`: `{sha, new_state}`.
  defp next_commit(state, repo) do
    count = state.repos[repo].commits + 1
    sha = blob_sha("#{repo} commit #{count}")
    {sha, put_in(state, [:repos, repo, :commits], count)}
  end

  defp tar_gz(repo, files) do
    entries = for {path, text} <- files, do: {String.to_charlist("#{repo}/#{path}"), text}

    file =
      Path.join(System.tmp_dir!(), "twin-archive-#{System.unique_integer([:positive])}.tar.gz")

    try do
      :ok = :erl_tar.create(String.to_charlist(file), entries, [:compressed])
      File.read!(file)
    after
      File.rm(file)
    end
  end

  # The file at `path` of the branch or the commit `ref`, or nil. A file of a commit's tree is its text alone: the
  # commit is its own last commit.
  defp ref_file(r, ref, path) do
    case r.branches[ref] do
      nil ->
        case get_in(r, [:trees, ref, path]) do
          nil -> nil
          text -> %{text: text, sha: blob_sha(text), commit: ref}
        end

      branch ->
        branch[path]
    end
  end

  # The files right in the folder `path` of the branch or the commit `ref`, as Gitea's contents read of a folder lists
  # them: each with its name, path, type and blob, and no content.
  defp ref_folder(r, ref, path) do
    files =
      r.branches[ref] ||
        Map.new(get_in(r, [:trees, ref]) || %{}, fn {p, text} ->
          {p, %{text: text, commit: ref}}
        end)

    for {file_path, file} <- Enum.sort(files),
        Path.dirname(file_path) == path,
        do: %{
          "name" => Path.basename(file_path),
          "path" => file_path,
          "type" => "file",
          "sha" => blob_sha(file.text),
          "last_commit_sha" => file.commit,
          "content" => nil
        }
  end

  defp blob_sha(text), do: Base.encode16(:crypto.hash(:sha, text), case: :lower)

  defp issues_in(state, title) do
    for {repo, r} <- state.repos,
        issue <- Map.values(r.issues),
        issue.column == title do
      issue_json(state, repo, issue)
    end
    |> Enum.sort_by(& &1["id"])
  end

  # The answer of `answer` to the issue or pull request numbered `n` of `items`, or 404 when there is none.
  defp with_item(state, items, n, answer) do
    case items[String.to_integer(n)] do
      nil -> {@not_found, state}
      item -> answer.(item)
    end
  end

  # The milestone that `id` names by its id, and else by its title: `fun` gets its title. Not found for none.
  defp with_milestone(state, r, id, fun) do
    title = Enum.find_value(r.milestones, fn {title, m} -> "#{m.id}" == id && title end) || id
    if Map.has_key?(r.milestones, title), do: fun.(title), else: {@not_found, state}
  end

  defp milestone_json(r, title) do
    m = r.milestones[title]
    held = for issue <- Map.values(r.issues), issue.milestone == title, do: issue.state

    %{
      "id" => m.id,
      "title" => title,
      "description" => m.description,
      "state" => m.state,
      "open_issues" => Enum.count(held, &(&1 == "open")),
      "closed_issues" => Enum.count(held, &(&1 == "closed")),
      "closed_at" => closed_at(m[:closed_at]),
      "due_on" => nil
    }
  end

  # A test can also set a close with no time, or with a text that is no time (conductor#499).
  defp closed_at(%DateTime{} = at), do: DateTime.to_iso8601(at)
  defp closed_at(at), do: at

  defp issue_by_id(r, id), do: Enum.find(Map.values(r.issues), &("#{&1.id}" == "#{id}"))

  # Gitea's state `all` lists the open and the closed issues (conductor#476).
  defp in_state?(_issue, "all"), do: true
  defp in_state?(issue, state), do: issue.state == state

  defp searched(state, params) do
    for {repo, r} <- Enum.sort(state.repos),
        issue <- Enum.sort_by(Map.values(r.issues), & &1.number, :desc),
        in_state?(issue, Map.get(params, "state", "open")),
        updated_since?(issue, params["since"]),
        do: issue_json(state, repo, issue)
  end

  # Gitea's `since` includes its own second (conductor#797).
  defp updated_since?(_issue, nil), do: true

  defp updated_since?(issue, since) do
    {:ok, since, _offset} = DateTime.from_iso8601(since)
    DateTime.compare(issue.updated_at, since) != :lt
  end

  defp searched_pulls(state, params) do
    for {repo, r} <- Enum.sort(state.repos),
        pull <- Enum.sort_by(Map.values(r.pulls), & &1.number, :desc),
        in_state?(pull, Map.get(params, "state", "open")),
        do: searched_pull_json(state, repo, pull)
  end

  # A pull request as Gitea's search of issues gives it, with the time of its merge (conductor#537).
  defp searched_pull_json(state, repo, pull),
    do: %{
      "number" => pull.number,
      "title" => "The pull request of #{pull.card}",
      "state" => pull.state,
      "body" => pull.body,
      "milestone" => nil,
      "repository" => repository_json(state, repo),
      "pull_request" => %{
        "merged" => pull.merged,
        "merged_at" => merged_at(pull)
      }
    }

  # A page of a Gitea list: `limit` items from page `page` (Gitea's defaults: page 1, 50 items).
  defp page(items, params) do
    limit = params |> Map.get("limit", "50") |> String.to_integer()
    page = params |> Map.get("page", "1") |> String.to_integer()
    Enum.slice(items, (page - 1) * limit, limit)
  end

  defp project(state),
    do: %{
      "id" => @project_id,
      "title" => state.project,
      "state" => "open",
      "is_closed" => false,
      "type" => "organization"
    }

  defp column_json({{id, title}, sorting}),
    do: %{
      "id" => id,
      "title" => title,
      "sorting" => sorting,
      "project_id" => @project_id,
      "default" => sorting == 1
    }

  defp comment_json(comment, id),
    do: %{
      "id" => id,
      "body" => comment.body,
      "user" => %{"login" => comment.author},
      "created_at" => DateTime.to_iso8601(comment.created_at),
      "updated_at" => DateTime.to_iso8601(comment.at)
    }

  defp issue_json(state, repo, issue),
    do: %{
      "id" => issue.id,
      "number" => issue.number,
      "state" => issue.state,
      "title" => issue.title,
      "body" => issue.body,
      "created_at" => DateTime.to_iso8601(issue.created_at),
      "labels" => Enum.map(issue.labels, &label_json(state, repo, &1)),
      # The projects of the organization that hold the issue, or null for none, as Gitea gives it (conductor#49).
      "projects" => projects_json(state, issue),
      # Gitea's time of the newest change of the issue (`stamp/2`).
      "updated_at" => DateTime.to_iso8601(issue.updated_at || state.now),
      # The milestone that holds the issue, or null for none, as Gitea gives it (conductor#425).
      "milestone" => issue.milestone && milestone_json(state.repos[repo], issue.milestone),
      "repository" => repository_json(state, repo)
    }

  defp projects_json(_state, %{other_project: title}) when is_binary(title),
    do: [%{"id" => @project_id - 1, "title" => title}]

  defp projects_json(_state, %{column: nil}), do: nil
  defp projects_json(state, _issue), do: [project(state)]

  defp repository_json(state, repo),
    do: %{"name" => repo, "owner" => state.org, "full_name" => "#{state.org}/#{repo}"}

  defp label_json(state, repo, name),
    do: %{
      "id" => label_id(name),
      "name" => name,
      "url" => "/api/v1/repos/#{state.org}/#{repo}/labels/#{name}"
    }

  # The twin's id of a label: the same for each name, as an org label of Gitea has one id.
  defp label_id(name), do: :erlang.phash2(name, 1_000_000) + 1

  # `merge_base` and `base.sha` tell whether the branch may be behind master (conductor#49); Gitea answers its stored
  # merge base, which can be older than the true one (conductor#495).
  defp merged_at(%{merged: true, merged_at: %DateTime{} = at}), do: DateTime.to_iso8601(at)
  defp merged_at(_pull), do: nil

  defp pull_json(state, repo, pull),
    do: %{
      "number" => pull.number,
      "title" => "The pull request of #{pull.card}",
      "state" => pull.state,
      "merged" => pull.merged,
      "merged_by" => if(pull.merged_by, do: %{"login" => pull.merged_by}),
      "mergeable" => not pull.conflict,
      "merge_base" => pull.stored_base || pull.merge_base,
      # The commit that the merge made on master (conductor#514): the twin names it after the head; null before the
      # merge, as Gitea answers it.
      "merge_commit_sha" => merge_commit(pull),
      # The time Gitea merged it, null before the merge (conductor#537).
      "merged_at" => merged_at(pull),
      # The time Gitea saw the pull request open (conductor#533).
      "created_at" => DateTime.to_iso8601(pull.created_at),
      "body" => pull.body,
      "head" => %{"sha" => pull.head, "ref" => pull.ref, "label" => pull.ref},
      "base" => %{"sha" => state.repos[repo].master, "ref" => "master", "label" => "master"}
    }

  # Gitea's timeline of an issue holds its moves, the changes of its labels and its comments in the order of their
  # writes (conductor#740, conductor#759). The twin adds each new Card to Draft on Tue 2026-12-01. It makes each move
  # and each change of a label one second later than the one before. A comment has the time of the item before it.
  defp history_json(state, repo, issue) do
    ends = Enum.map(tl(issue.moves), & &1.comments) ++ [length(issue.comments)]

    for {{move, to}, second} <- issue.moves |> Enum.zip(ends) |> Enum.with_index(),
        item <- [move_json(state, repo, move) | comments_json(issue, move.comments, to)],
        do:
          Map.put(
            item,
            "created_at",
            DateTime.to_iso8601(DateTime.add(~U[2026-12-01 00:00:00Z], second))
          )
  end

  defp move_json(state, repo, %{type: "label"} = item),
    do: %{
      "type" => "label",
      "user" => %{"login" => item.by},
      "body" => item.body,
      "label" => label_json(state, repo, item.label)
    }

  defp move_json(_state, _repo, move),
    do: %{"type" => move.type, "user" => %{"login" => move.by}, "project_id" => @project_id}

  # The comments of the issue after its first `from` comments, up to its comment number `to`.
  defp comments_json(issue, from, to),
    do:
      for(
        comment <- Enum.slice(issue.comments, from, to - from),
        do: %{
          "type" => "comment",
          "user" => %{"login" => comment.author},
          "body" => comment.body
        }
      )

  # The timeline of an issue that is no pull request.
  defp issue_timeline(state, repo, r, %{"number" => n} = params) do
    with_item(state, r.issues, n, fn issue ->
      pulls =
        for pull <- pulls(state, repo),
            pull.card == "#{repo}##{issue.number}",
            pull.link != nil,
            do: pull_ref_json(state, repo, pull)

      {{200, page(history_json(state, repo, issue) ++ pulls, params)}, state}
    end)
  end

  # Gitea writes a `pull_push` item at each push to the branch of an open pull request, and none for the commits that
  # open it (conductor#533). Its body names the pushed commits.
  defp pull_push_json(pull),
    do:
      for(
        {head, at} <- pull.pushes,
        do: %{
          "type" => "pull_push",
          "created_at" => DateTime.to_iso8601(at),
          "body" => JSON.encode!(%{"is_force_push" => false, "commit_ids" => [head]})
        }
      )

  defp pull_ref_json(state, repo, pull),
    do: %{
      "type" => "pull_ref",
      "ref_action" => pull.link,
      "ref_issue" => %{
        "number" => pull.number,
        "state" => pull.state,
        "pull_request" => %{"merged" => pull.merged},
        "repository" => repository_json(state, repo)
      }
    }

  defp parse(card) do
    [repo, number] = String.split(card, "#", parts: 2)
    {repo, String.to_integer(number)}
  end
end
