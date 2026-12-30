defmodule Conductor.Adapters.GitHost.Gitea.Twin do
  @moduledoc """
  The Gitea twin: a stateful copy of the Gitea routes that the Gitea Adapter calls, for the tests (conductor#63,
  docs/decisions/0022-gitea-twin.md). `start/0` starts it once for the whole suite (test/test_helper.exs): Bandit serves
  `Conductor.Adapters.GitHost.Gitea.Twin.Router` on a free local port, and the app's config points the Gitea Adapter's `url` at it. So the
  real Gitea Adapter sends real HTTP, and every process (a test, the StateKeeper, a Command's job) reaches the twin with
  no setup.

  Each test makes its own test org with `new_org/0`: its own Board project, with the four columns of the Board, and
  its own repositories, Cards, pull requests and CI results. So tests run at the same time and never share data. A
  test org is test data in memory, not a real org. The Gitea Adapter keeps its one org from config: the twin answers
  each test org under that org's name. `Conductor.Adapters.GitHost.Gitea.Twin.Route` names the test org of the
  calling process in a request header, as the Ecto sandbox ties the database data of a test to its process. A
  request with no test org, such as one of the Poller, gets one shared org that no test writes to.

  The functions below are the Owner's and the Engineer's actions on Gitea, and the reads a test asserts on. The Gitea
  Adapter itself reaches the twin only over HTTP.
  """

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin.Answers
  alias Conductor.Adapters.GitHost.Gitea.Twin.Route

  # The org of a request that names no test org.
  @shared "shared"

  @doc """
  Starts the twin for the suite and points the Gitea Adapter's `url` at it. The twin lives as long as the caller, the
  process of the test run. The option `card_body` gives the text of each new Card (default none): test/test_helper.exs
  gives a text that passes SpecValid (conductor#199), so a Card in Build gets its Engineer.
  """
  @spec start(keyword()) :: :ok
  def start(opts \\ []) do
    config = Application.get_env(:conductor, Gitea, [])
    card_body = Keyword.get(opts, :card_body, "")

    children = [
      %{
        id: __MODULE__,
        start:
          {Agent, :start_link,
           [
             fn -> %{@shared => Answers.new(config, card_body), card_body: card_body} end,
             [name: __MODULE__]
           ]}
      },
      Supervisor.child_spec(
        {Bandit,
         plug: Conductor.Adapters.GitHost.Gitea.Twin.Router,
         ip: :loopback,
         port: 0,
         startup_log: false},
        id: :http
      )
    ]

    {:ok, supervisor} = Supervisor.start_link(children, strategy: :one_for_one)
    [bandit] = for {:http, pid, _type, _modules} <- Supervisor.which_children(supervisor), do: pid
    {:ok, {_ip, port}} = ThousandIsland.listener_info(bandit)

    # The real Gitea's url stays for the contract tests, whose cassettes record and replay the real Gitea.
    Application.put_env(:conductor, __MODULE__, gitea_url: Keyword.fetch!(config, :url))
    Application.put_env(:conductor, Gitea, Keyword.put(config, :url, "http://127.0.0.1:#{port}"))
  end

  @doc "The base URL of the twin, the Gitea Adapter's `url`."
  @spec url() :: String.t()
  def url, do: :conductor |> Application.fetch_env!(Gitea) |> Keyword.fetch!(:url)

  @doc """
  Runs `fun` on the state of test org `org`: `fun` gives `{reply, new_state}`. The Router answers each call with it,
  with `org` from the call's header, or the shared org. An org the twin does not hold answers 404 and names it.
  """
  @spec update(String.t() | nil, (map() -> {reply, map()})) :: reply | {404, map()}
        when reply: term()
  def update(org, fun) do
    org = org || @shared

    Agent.get_and_update(__MODULE__, fn
      %{^org => state} = orgs ->
        {reply, next} = fun.(state)
        {reply, Map.put(orgs, org, Answers.stamp(state, next))}

      orgs ->
        {{404, %{"message" => "the Gitea twin has no test org #{org}"}}, orgs}
    end)
  end

  @doc """
  Makes a new test org with its own Board, and gives its name. The calling process and the processes it starts act on
  this org, in the twin and through the Gitea Adapter.
  """
  @spec new_org() :: String.t()
  def new_org do
    org = "twin-org-#{System.unique_integer([:positive])}"
    config = Application.fetch_env!(:conductor, Gitea)
    Agent.update(__MODULE__, &Map.put(&1, org, Answers.new(config, &1.card_body)))
    Route.use_org(org)
    org
  end

  @doc """
  The Owner files a Card in `repo` of the test org and the Board puts it in Draft. Gives the Card as
  `<repo>#<number>`.
  """
  @spec add_card(String.t()) :: String.t()
  def add_card(repo \\ "conductor"), do: update(&Answers.add_card(&1, repo))

  @doc "The Owner drags the Card into the column titled `column`."
  @spec move(String.t(), String.t()) :: :ok
  def move(card, column), do: update(&{:ok, Answers.put_column(&1, card, column)})

  @doc """
  The webhook that Gitea sends for a change of the Card, such as the Owner's drag on the Board: the headers and the
  raw JSON body of an issue event, signed with `secret` as Gitea signs it (`X-Gitea-Signature`, the hex HMAC-SHA256
  of the body). The test posts it to the API (conductor#97).
  """
  # shortcut: [sc-40a17206] the shape of Gitea's issue event, with no recorded webhook yet; the upgrade path is
  # Dendral-Platform#742, which lets Gitea reach Conductor, so a real webhook goes into test/cassettes
  @spec issue_webhook(String.t(), String.t()) :: {[{String.t(), String.t()}], String.t()}
  def issue_webhook(card, secret) do
    [repo, number] = String.split(card, "#", parts: 2)
    org = Application.fetch_env!(:conductor, Gitea)[:org]
    number = String.to_integer(number)

    webhook(
      "issues",
      %{
        "action" => "edited",
        "number" => number,
        "issue" => %{"number" => number},
        "repository" => %{
          "name" => repo,
          "full_name" => "#{org}/#{repo}",
          "owner" => %{"login" => org}
        }
      },
      secret
    )
  end

  @doc "A webhook of Gitea's event `event` with the body `payload`, signed with `secret`: its headers and raw body."
  @spec webhook(String.t(), map(), String.t()) :: {[{String.t(), String.t()}], String.t()}
  def webhook(event, payload, secret) do
    body = Jason.encode!(payload)
    signature = :crypto.mac(:hmac, :sha256, secret, body) |> Base.encode16(case: :lower)
    {[{"x-gitea-event", event}, {"x-gitea-signature", signature}], body}
  end

  @doc "The Card is on another project of the organization, titled `title`, such as the harness's board (conductor#17)."
  @spec put_on_other_project(String.t(), String.t()) :: :ok
  def put_on_other_project(card, title),
    do: update(&{:ok, Answers.put_other_project(&1, card, title)})

  @doc "The Owner takes the Card off the Board: the Card is in no column."
  @spec take_off_board(String.t()) :: :ok
  def take_off_board(card), do: update(&{:ok, Answers.put_column(&1, card, nil)})

  @doc """
  The Owner makes the Board's columns again: the same titles, with new ids from `first` on. The real Board's ids are
  21 to 24.
  """
  @spec renumber_columns(pos_integer()) :: :ok
  def renumber_columns(first), do: update(&{:ok, Answers.renumber_columns(&1, first)})

  @doc "The Owner makes a new column titled `title`, after the last column of the Board (conductor#123)."
  @spec add_column(String.t()) :: :ok
  def add_column(title), do: update(&{:ok, Answers.add_column(&1, title)})

  @doc "The TechLead writes the Card's text: `body`, the whole text of its issue."
  @spec write_card(String.t(), String.t()) :: :ok
  def write_card(card, body), do: update(&{:ok, Answers.put_body(&1, card, body)})

  @doc """
  A session files a Card in `repo` with the text `body` at `at`, the time that Gitea stamps on it (conductor#596).
  """
  @spec file_card(String.t(), String.t(), DateTime.t()) :: String.t()
  def file_card(repo, body, at) do
    card = add_card(repo)
    :ok = update(&{:ok, Answers.put_filed(&1, card, body, at)})
    card
  end

  @doc ~s(The Owner or the TechLead adds the label `name` to the Card, such as "change/irreversible".)
  @spec label(String.t(), String.t()) :: :ok
  def label(card, name), do: update(&{:ok, Answers.put_label(&1, card, name)})

  @doc "An account gives the label `from` of the Card's repo the name `to` (conductor#759)."
  @spec rename_label(String.t(), String.t(), String.t()) :: :ok
  def rename_label(card, from, to),
    do: update(&{:ok, Answers.rename_label(&1, card, from, to)})

  @doc """
  The Engineer opens a pull request of the Card, with `head` as its newest commit, that changes the files `files`. Its
  body closes the Card, `Closes #<n>`, unless the option `body` gives another. A renamed file is `{old, new}` (conductor#777). The option `branch` names its branch
  (default `feature/<n>-work`). The option `at` gives the time Gitea saw it open (conductor#533). The twin links it to
  the Card by Gitea's rule (conductor#160).
  """
  @spec open_pull_request(
          String.t(),
          String.t(),
          [String.t() | {String.t(), String.t()}],
          keyword()
        ) :: :ok
  def open_pull_request(card, head, files \\ [], options \\ []),
    do: update(&{:ok, Answers.open_pull(&1, card, head, files, options)})

  @doc "The Engineer closes the Card's newest pull request with no merge."
  @spec close_pull_request(String.t()) :: :ok
  def close_pull_request(card), do: update(&{:ok, Answers.close_newest(&1, card)})

  @doc "The Engineer writes `body` as the body of the Card's newest pull request; Gitea links it again by its rule."
  @spec edit_pull_body(String.t(), String.t()) :: :ok
  def edit_pull_body(card, body), do: update(&{:ok, Answers.put_pull_body(&1, card, body)})

  @doc ~s(The link that Gitea set from the Card's newest pull request to the Card: "closes", "neutered" or nil.)
  @spec link(String.t()) :: String.t() | nil
  def link(card), do: read(&Answers.newest_pull(&1, card).link)

  @doc ~s(The state of the Card's issue: "open" or "closed".)
  @spec state(String.t()) :: String.t()
  def state(card), do: read(&Answers.issue(&1, card).state)

  @doc """
  CI reports `state`, such as "success" or "failure", on the newest commit of the Card's pull request, at `at`
  (conductor#537). Default the time of the call.
  """
  @spec ci(String.t(), String.t(), DateTime.t() | nil) :: :ok
  def ci(card, state, at \\ nil), do: update(&{:ok, Answers.put_ci(&1, card, state, at)})

  @doc """
  The newest state of each commit status that Conductor posted on the newest commit of the Card's pull request, by
  context, such as `%{"conductor/CIGreen" => "failure"}` (conductor#54).
  """
  @spec statuses(String.t()) :: %{String.t() => String.t()}
  def statuses(card), do: read(&Answers.statuses(&1, card))

  @doc """
  The description of each commit status posted on the newest commit of the Card's pull request, by context
  (conductor#54).
  """
  @spec descriptions(String.t()) :: %{String.t() => String.t()}
  def descriptions(card), do: read(&Answers.descriptions(&1, card))

  @doc """
  A person or a script posts the commit status `context` with the state `state` and the link `target_url` on the
  newest commit of the Card's pull request (conductor#54). The option `at` gives the time Gitea stamps on it, as
  `created_at` and `updated_at` (conductor#673). The option `description` gives its text, such as the
  `Canceled after 22s` of a cancelled job (conductor#775).
  """
  @spec post_status(String.t(), String.t(), String.t(), String.t(), keyword()) :: :ok
  def post_status(card, context, state, target_url, options \\ []),
    do:
      update(
        &{:ok,
         Answers.post_status(
           &1,
           card,
           Map.merge(
             %{
               "context" => context,
               "status" => state,
               "description" => options[:description] || "",
               "target_url" => target_url
             },
             stamp(options[:at])
           )
         )}
      )

  @doc """
  The Gitea Actions job `context` posts its status `state` on the newest commit of the Card's pull request, with the
  options of `post_status/5`. Its link names a run and a job, as Gitea writes it (conductor#673, conductor#775).
  """
  @spec job_status(String.t(), String.t(), String.t(), keyword()) :: :ok
  def job_status(card, context, state, options \\ []) do
    [repo, _number] = String.split(card, "#", parts: 2)
    org = Application.fetch_env!(:conductor, Gitea)[:org]
    job = System.unique_integer([:positive])
    post_status(card, context, state, "/#{org}/#{repo}/actions/runs/7/jobs/#{job}", options)
  end

  # The times Gitea stamps on a status at its write; none with no time.
  defp stamp(nil), do: %{}

  defp stamp(%DateTime{} = at),
    do: %{"created_at" => DateTime.to_iso8601(at), "updated_at" => DateTime.to_iso8601(at)}

  @doc """
  A CI job of master, or the smoke test of `dendral infra apply`, posts the status `context` with the state `state`,
  such as `failure`, on the merge commit of the Card's pull request (conductor#514).
  """
  @spec post_merge_status(String.t(), String.t(), String.t()) :: :ok
  def post_merge_status(card, context, state),
    do:
      update(
        &{:ok,
         Answers.post_merge_status(&1, card, %{
           "context" => context,
           "status" => state,
           "description" => "",
           "target_url" => ""
         })}
      )

  @doc "The newest state of each status context on the merge commit of the Card's pull request (conductor#514)."
  @spec merge_statuses(String.t()) :: %{String.t() => String.t()}
  def merge_statuses(card), do: read(&Answers.merge_statuses(&1, card))

  @doc "The log of the twin's one CI job in the Card's repo is `log` from now on (conductor#674)."
  @spec job_log(String.t(), String.t()) :: :ok
  def job_log(card, log), do: update(&{:ok, Answers.put_job_log(&1, card, log)})

  @doc """
  The CI job `job` (2 or more) of the check `context` fails on the newest commit of the Card's pull request, next to the
  twin's CI job of `ci/3`. Its log is `log` (conductor#737).
  """
  @spec failed_job(String.t(), pos_integer(), String.t(), String.t()) :: :ok
  def failed_job(card, job, context, log) do
    [repo, _number] = String.split(card, "#", parts: 2)
    org = Application.fetch_env!(:conductor, Gitea)[:org]
    :ok = update(&{:ok, Answers.put_failed_job(&1, card, job, log)})
    post_status(card, context, "failure", "/#{org}/#{repo}/actions/runs/1/jobs/#{job}")
  end

  @doc """
  The run `id` of the workflow file `file` in `repo`, which started at `at`, in Unix seconds, with `jobs` (conductor#670).
  Each job has a `name`. One that ran has `wait`, the seconds from the start of the run to its own start, and `took`, its
  run time. Else it has the `status` that Gitea names, such as `queued`. The same `id` again replaces the run.

  The jobs have the form of the real answer in `test/cassettes/gitea_ci_jobs.json`. No recording of the list of runs
  exists yet: an Engineer holds no Gitea token, and the Gitea tool of its session leaves out `path`, which the Adapter
  reads. So the form of a run comes from the API description of Gitea 28.3.0. The TechLead checks the first real read of
  the CI Sensor after the Deploy, and conductor#670 stays open until then.
  """
  @spec ci_run(String.t(), pos_integer(), String.t(), integer(), [map()]) :: :ok
  def ci_run(repo, id, file, at, jobs) do
    jobs = Enum.map(jobs, &ci_job(&1, id, at))
    over? = Enum.all?(jobs, &(&1["status"] == "completed"))

    run = %{
      "id" => id,
      "path" => "#{file}@refs/heads/master",
      "status" => if(over?, do: "completed", else: "in_progress"),
      "created_at" => iso(at)
    }

    update(&{:ok, Answers.put_ci_run(&1, repo, run, jobs)})
  end

  # Gitea writes the time 0 for a job that did not start or end.
  defp ci_job(%{name: name} = job, run, at) do
    {started, ended} =
      if job[:took], do: {at + job.wait, at + job.wait + job.took}, else: {job[:started] || 0, 0}

    %{
      "id" => run * 100 + :erlang.phash2(name, 100),
      "run_id" => run,
      "run_attempt" => Map.get(job, :attempt, 1),
      "name" => name,
      "status" => Map.get(job, :status, "completed"),
      "conclusion" => Map.get(job, :conclusion, if(job[:took], do: "success")),
      "created_at" => iso(at),
      "started_at" => iso(started),
      "completed_at" => iso(ended)
    }
  end

  defp iso(at), do: at |> DateTime.from_unix!() |> DateTime.to_iso8601()

  @doc "How many times Conductor read the log of a CI job in the Card's repo (conductor#674)."
  @spec log_reads(String.t()) :: non_neg_integer()
  def log_reads(card), do: read(&Answers.log_reads(&1, card))

  @doc "How many commit statuses Conductor posted on the Card's repo, on any commit (conductor#54)."
  @spec status_posts(String.t()) :: non_neg_integer()
  def status_posts(card), do: read(&Answers.status_posts(&1, card))

  @doc """
  Another Card merges: master of the Card's repo gets a new commit, so its open pull requests are behind master. The
  option `files` gives the files that the commit changes (default `["lib/other.ex"]`, nil for an answer of Gitea that
  names none), and `from` the Card that merged (conductor#777).
  """
  @spec move_master(String.t(), keyword()) :: :ok
  def move_master(card, options \\ []) do
    files = Keyword.get(options, :files, ["lib/other.ex"])
    update(&{:ok, Answers.move_master(&1, card, files, options[:from])})
  end

  @doc """
  The repo `repo` gets the CI file of PR QA with the job `test`, which runs on each pull request and at each push to
  master (conductor#777).
  """
  @spec ci_on_master(String.t()) :: :ok
  def ci_on_master(repo) do
    text = """
    name: PR QA
    on:
      pull_request:
        branches: [master]
      push:
        branches: [master]
    jobs:
      test: {}
    """

    commit_file(repo, ".gitea/workflows/pr-qa.yml", text)
  end

  @doc """
  The CI job `job` of PR QA reports `state` on the newest commit of master of `repo` (conductor#777). The option
  `description` gives its text, such as `Canceled after 22s`, and `on` another commit.
  """
  @spec master_ci(String.t(), String.t(), String.t(), keyword()) :: :ok
  def master_ci(repo, job, state, options \\ []) do
    org = Application.fetch_env!(:conductor, Gitea)[:org]

    status = %{
      "context" => "PR QA / #{job} (push)",
      "status" => state,
      "description" => options[:description] || "",
      "target_url" => "/#{org}/#{repo}/actions/runs/9/jobs/1"
    }

    update(&{:ok, Answers.post_on(&1, repo, options[:on] || Answers.master(&1, repo), status)})
  end

  @doc "The newest commit of master of `repo` (conductor#777)."
  @spec master(String.t()) :: String.t()
  def master(repo), do: read(&Answers.master(&1, repo))

  @doc """
  Gitea has not yet stored the true merge base of the Card's newest pull request (conductor#495): its read answers an
  older one, while the branch holds the newest master.
  """
  @spec stale_merge_base(String.t()) :: :ok
  def stale_merge_base(card), do: update(&{:ok, Answers.put_stale_merge_base(&1, card)})

  @doc "Master changes the same lines as the Card's newest pull request, so Gitea cannot update its branch."
  @spec conflict(String.t()) :: :ok
  def conflict(card), do: update(&{:ok, Answers.put_conflict(&1, card)})

  @doc """
  Another Card merges in the same second as the next merge of the Card (conductor#308): master gets a new commit after
  the caller read the pull request and before its merge, and Gitea refuses the merge with a 409. The pull request is
  behind master after it.
  """
  @spec race_merge(String.t()) :: :ok
  def race_merge(card), do: update(&{:ok, Answers.put_fault(&1, card, :merge, :master_moves)})

  @doc """
  The Engineer pushes `head` in the same second as the next merge of the Card (conductor#728): the branch gets the new
  commit after the caller read the pull request and before its merge, so Gitea's head check refuses the merge.
  """
  @spec race_push(String.t(), String.t()) :: :ok
  def race_push(card, head),
    do: update(&{:ok, Answers.put_fault(&1, card, :merge, {:head_moves, card, head})})

  @doc "The Engineer merges the newest master into the Card's branch, fixes each conflict, and pushes `head`."
  @spec merge_master(String.t(), String.t()) :: :ok
  def merge_master(card, head), do: update(&{:ok, Answers.merge_master(&1, card, head)})

  @doc "The Owner merges the Card's pull request, at `at` (conductor#537). Default the time of the call."
  @spec owner_merges(String.t(), DateTime.t() | nil) :: :ok
  def owner_merges(card, at \\ nil), do: update(&{:ok, Answers.merge_newest(&1, card, at)})

  @doc """
  A new Card whose pull request the Owner merged at `merged_at`, `wait` seconds after its CI turned green. The merge
  budget of conductor#537 reads such merges from the history.
  """
  @spec merged_after_green(DateTime.t(), pos_integer()) :: :ok
  def merged_after_green(merged_at, wait) do
    card = add_card()
    open_pull_request(card, "head-#{System.unique_integer([:positive])}")
    ci(card, "success", DateTime.add(merged_at, -wait))
    owner_merges(card, merged_at)
  end

  @doc """
  A new Card with the text `body` in Review: its pull request changes `lib/report.ex`, and its CI turned green at
  `green_at` (conductor#537).
  """
  @spec green_in_review(String.t(), DateTime.t()) :: String.t()
  def green_in_review(body, green_at) do
    card = add_card()
    write_card(card, body)
    move(card, "Build")
    open_pull_request(card, "c0ffee1", ["lib/report.ex"])
    ci(card, "success", green_at)
    move(card, "Review")
    card
  end

  @doc """
  The next call of `route` about the Card fails, once: it answers the status `kind`, `500` or `404`. `route` is one
  of the routes of one Card: `:issue`, `:edit_issue`, `:timeline`, `:labels`, `:remove_label`, `:comments`,
  `:issue_comments`, `:move`, `:add`, `:pulls`, `:pull`, `:pull_files`, `:pull_commits`, `:pull_diff`, `:status`, `:post_status`, `:merge`, `:update_pull`, `:contents`, `:run_jobs`, `:job_logs`,
  or `:create_branch`.
  """
  @spec fail(String.t(), atom(), 500 | 404) :: :ok
  def fail(card, route, kind), do: update(&{:ok, Answers.put_fault(&1, card, route, kind)})

  @doc "The next `n` calls of `route` about the Card fail, as `fail/3` makes one call fail (conductor#495)."
  @spec fail_times(String.t(), atom(), pos_integer(), 500 | 404) :: :ok
  def fail_times(card, route, n, kind),
    do: update(&{:ok, Answers.put_fault(&1, card, route, {:times, n, kind})})

  @doc "The call of `route` about the Card after the next `n` calls fails, once (conductor#495)."
  @spec fail_after(String.t(), atom(), non_neg_integer(), 500 | 404) :: :ok
  def fail_after(card, route, n, kind),
    do: update(&{:ok, Answers.put_fault(&1, card, route, {:after, n, kind})})

  @doc "The next call of `route` about `repo` fails, once, as `fail/3` does (conductor#670)."
  @spec fail_repo(String.t(), atom(), 500 | 404) :: :ok
  def fail_repo(repo, route, kind), do: fail(repo <> "#0", route, kind)

  @doc "The failure on demand that still waits for a call of `route` about the Card, or nil."
  @spec fault(String.t(), atom()) :: term()
  def fault(card, route), do: read(&Answers.fault(&1, card, route))

  @doc """
  The next call of `route` about the whole Board fails, once, as `fail/3` does: `route` is `:projects`, `:columns` or
  `:column_issues`, or `:org_repos`.
  """
  @spec fail_board(atom(), 500 | 404) :: :ok
  def fail_board(route, kind), do: update(&{:ok, Answers.put_board_fault(&1, route, kind)})

  @doc "The twin answers page `page` of the list of `route` about the whole Board again as the next page, once."
  @spec repeat_page(atom(), pos_integer()) :: :ok
  def repeat_page(route, page),
    do: update(&{:ok, Answers.put_board_fault(&1, route, {:after, page, {:page, page}})})

  @doc "The Owner or the TechLead makes the Card `card` depend on the Card `blocker`: `card` waits on it."
  @spec depend(String.t(), String.t()) :: :ok
  def depend(card, blocker), do: update(&{:ok, Answers.put_blocker(&1, card, blocker)})

  @doc ~s(The Owner or the TechLead puts the Card in the milestone titled `title` of its repo, such as "Feature parity".)
  @spec put_milestone(String.t(), String.t()) :: :ok
  def put_milestone(card, title), do: update(&{:ok, Answers.put_milestone(&1, card, title)})

  @doc "The Owner or the TechLead makes the milestone titled `title` of `repo`, open and with no description."
  @spec add_milestone(String.t(), String.t()) :: :ok
  def add_milestone(repo, title), do: update(&{:ok, Answers.add_milestone(&1, repo, title)})

  @doc """
  The Owner or the TechLead closes the milestone titled `title` of `repo` at `at` (conductor#485, conductor#499). A test
  can give nil or a text that is no time as `at`.
  """
  @spec close_milestone(String.t(), String.t(), DateTime.t() | String.t() | nil) :: :ok
  def close_milestone(repo, title, at \\ ~U[2026-12-01 00:00:00Z]),
    do: update(&{:ok, Answers.set_milestone_state(&1, repo, title, "closed", at)})

  @doc "The Owner or the TechLead writes `description` as the description of the milestone titled `title` of `repo`."
  @spec describe_milestone(String.t(), String.t(), String.t()) :: :ok
  def describe_milestone(repo, title, description),
    do: update(&{:ok, Answers.describe_milestone(&1, repo, title, description)})

  @doc "The id of the milestone titled `title` of `repo`."
  @spec milestone_id(String.t(), String.t()) :: pos_integer()
  def milestone_id(repo, title), do: read(&Answers.milestone(&1, repo, title).id)

  @doc ~s(The state of the milestone titled `title` of `repo`: "open" or "closed".)
  @spec milestone_state(String.t(), String.t()) :: String.t()
  def milestone_state(repo, title), do: read(&Answers.milestone(&1, repo, title).state)

  @doc "A new Card in Draft with the name `card`, such as `conductor#501` (conductor#797)."
  @spec put_card(String.t()) :: String.t()
  def put_card(card), do: update(&Answers.put_card(&1, card))

  @doc "A person deletes the Card (conductor#797)."
  @spec delete(String.t()) :: :ok
  def delete(card), do: update(&{:ok, Answers.delete(&1, card)})

  @doc "A person gives the Card the title `title` (conductor#797)."
  @spec title(String.t(), String.t()) :: :ok
  def title(card, title), do: update(&{:ok, Answers.put_field(&1, card, :title, title)})

  @doc "A person opens the Card again (conductor#797)."
  @spec reopen(String.t()) :: :ok
  def reopen(card), do: update(&{:ok, Answers.put_field(&1, card, :state, "open")})

  @doc "A person takes the Card out of its milestone (conductor#797)."
  @spec leave_milestone(String.t()) :: :ok
  def leave_milestone(card), do: update(&{:ok, Answers.put_field(&1, card, :milestone, nil)})

  @doc "A person removes the dependency of `card` on `blocker` (conductor#797)."
  @spec undepend(String.t(), String.t()) :: :ok
  def undepend(card, blocker) do
    update(
      &{:ok,
       Answers.put_field(&1, card, :blockers, Answers.issue(&1, card).blockers -- [blocker])}
    )
  end

  @doc "The open milestone `title` of `repo` with the id `id`, which holds the Cards `cards` (conductor#797)."
  @spec hold_milestone(String.t(), pos_integer(), String.t(), [String.t()]) :: :ok
  def hold_milestone(repo, id, title, cards),
    do: update(&{:ok, Answers.hold_milestone(&1, repo, id, title, cards)})

  @doc "A person gives the milestone `from` of `repo` the title `to` (conductor#797)."
  @spec rename_milestone(String.t(), String.t(), String.t()) :: :ok
  def rename_milestone(repo, from, to) do
    # Gitea updates none of the Cards, so this change skips the stamp of `update/2`.
    org = test_org()

    Agent.update(
      __MODULE__,
      &Map.update!(&1, org, fn s -> Answers.rename_milestone(s, repo, from, to) end)
    )
  end

  @doc "`seconds` pass on Gitea's clock (conductor#797)."
  @spec pass_time(pos_integer()) :: :ok
  def pass_time(seconds), do: update(&{:ok, Answers.pass_time(&1, seconds)})

  @doc "Each change of a Card takes `seconds` on Gitea's clock, 1 by default: 0 puts all in one second (conductor#797)."
  @spec tick(non_neg_integer()) :: :ok
  def tick(seconds), do: update(&{:ok, %{&1 | tick: seconds}})

  @doc """
  Runs `fun`, and gives its result and each request that the twin answered in it, oldest first: its route, such as
  `:dependencies`, and its Card or nil (conductor#797).
  """
  @spec requests((-> result)) :: {result, [{atom(), String.t() | nil}]} when result: term()
  def requests(fun) do
    update(&{:ok, %{&1 | requests: []}})
    result = fun.()
    {result, Enum.reverse(read(& &1.requests))}
  end

  @doc "The Card's issue closes, as a merge of its pull request closes it."
  @spec close(String.t()) :: :ok
  def close(card), do: update(&{:ok, Answers.close(&1, card)})

  @doc "A person pushes a commit to master of `repo` that writes `text` to the file at `path`."
  @spec commit_file(String.t(), String.t(), String.t()) :: :ok
  def commit_file(repo, path, text), do: update(&{:ok, Answers.commit_file(&1, repo, path, text)})

  @doc """
  The Engineer's commit `sha` of `repo` holds `files`, a map of each path to its text, and no other file
  (conductor#198). The archive of `sha` gives them.
  """
  @spec commit_tree(String.t(), String.t(), %{String.t() => String.t()}) :: :ok
  def commit_tree(repo, sha, files), do: update(&{:ok, Answers.put_tree(&1, repo, sha, files)})

  @doc "The text of the file at `path` on `branch` of `repo`, or nil when the branch has no such file."
  @spec file(String.t(), String.t(), String.t()) :: String.t() | nil
  def file(repo, branch, path), do: read(&Answers.file(&1, repo, branch, path))

  @doc "The files of `branch` of `repo`, each with its text, blob and commit, or nil when the repo lacks the branch."
  @spec branch(String.t(), String.t()) :: map() | nil
  def branch(repo, branch), do: read(&Answers.branch(&1, repo, branch))

  @doc "Every pull request of `repo`, open or closed, oldest first."
  @spec pulls(String.t()) :: [map()]
  def pulls(repo), do: read(&Answers.pulls(&1, repo))

  @doc "The column title of the Card, or nil for a Card in no column of the Board."
  @spec column(String.t()) :: String.t() | nil
  def column(card), do: read(&Answers.issue(&1, card).column)

  @doc "The label names of the Card, oldest first."
  @spec labels(String.t()) :: [String.t()]
  def labels(card), do: read(&Answers.issue(&1, card).labels)

  @doc "The text of each comment on the Card, oldest first, whatever account wrote it."
  @spec comments(String.t()) :: [String.t()]
  def comments(card),
    do: read(&for(comment <- Answers.issue(&1, card).comments, do: comment.body))

  @doc "The account `author`, such as an Engineer's, writes the comment `body` on the Card at `at` (conductor#165)."
  @spec comment(String.t(), String.t(), String.t(), DateTime.t()) :: :ok
  def comment(card, body, author, at \\ DateTime.utc_now(:second)),
    do: update(&{:ok, Answers.put_comment(&1, card, body, author, at)})

  @doc """
  An account with write access edits the comment `id` of the Card (its place on the Card, from 1) to `body` at `at`
  (conductor#760).
  """
  @spec edit_comment(String.t(), pos_integer(), String.t(), DateTime.t()) :: :ok
  def edit_comment(card, id, body, at \\ DateTime.utc_now(:second)),
    do: update(&{:ok, Answers.edit_comment(&1, card, id, body, at)})

  @doc "The diff of the Card's newest pull request becomes `diff` (conductor#165)."
  @spec diff(String.t(), String.t()) :: :ok
  def diff(card, diff), do: update(&{:ok, Answers.put_diff(&1, card, diff)})

  @doc """
  The Engineer pushes `head` to the Card's newest pull request at `at` (default now); its diff is now `diff`. CI has not
  reported on it. Gitea writes a `pull_push` item of the push (conductor#533).
  """
  @spec push(String.t(), String.t(), String.t(), DateTime.t() | nil) :: :ok
  def push(card, head, diff, at \\ nil),
    do: update(&{:ok, Answers.push(&1, card, head, diff, at || DateTime.utc_now())})

  @doc "The newest pull request of the Card: its number, head, state and whether it is merged."
  @spec pull_request(String.t()) :: map() | nil
  def pull_request(card), do: read(&Answers.newest_pull(&1, card))

  # The test's own actions and reads act on the test org of the calling process.
  defp update(fun), do: update(test_org(), fun)

  defp read(fun) do
    org = test_org()
    Agent.get(__MODULE__, &fun.(Map.fetch!(&1, org)))
  end

  defp test_org,
    do: Route.test_org() || raise("the test makes its test org first: Twin.new_org/0")
end
