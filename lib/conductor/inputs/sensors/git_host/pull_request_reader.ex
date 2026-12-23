defmodule Conductor.Inputs.Sensors.GitHost.PullRequestReader do
  @moduledoc """
  Reads the pull request of a Card and the Comments on the Card and its pull request for the GitHost Sensor
  (guides/architecture/modules.md, section 1). The pull request, its CI result and the files it changes give the
  Card's `PullRequest` Fact; every comment on the Card and on that pull request gives its `Comments` Fact, which keeps
  those of the Owner and the TechLead (conductor#57). With the newest commit of the pull request, `EpicReader` reads the
  Card's `Epic` Fact from the Card's milestone (conductor#201, conductor#425). With the newest commit of master, it reads the checks that the repo's CI files
  require, for the Card's `RequiredChecks` Fact (conductor#122). For a merged pull request of a Card whose text names a
  smoke test (`Conductor.Core.CardSpec.smoke?/1`), it reads the statuses of the merge commit on master, for the Check
  `Shipped` (conductor#514); it reads none for any other Card, which `Shipped` passes at once. While CI on the newest
  commit failed, it reads the log of each failed job once for that commit, and keeps the Owner step that each log names
  (`failed_jobs`, conductor#674); a later read of the same red commit takes them from the StateKeeper's `PullRequest`
  Fact. It reads through the GitHost Adapter and changes nothing.
  """

  alias Conductor.Adapters.GitHost
  alias Conductor.Core.CardSpec
  alias Conductor.Core.Facts.Comments
  alias Conductor.Core.Facts.PullRequest
  alias Conductor.Core.Facts.RequiredChecks
  alias Conductor.Inputs.Sensors.GitHost.EpicReader
  alias Conductor.Runtime.StateKeeper

  @doc """
  The `PullRequest` Fact, the `Epic` Fact, the `Comments` Fact and the `RequiredChecks` Fact of `card`, whose text is
  `body`, and which is in the milestone with the id `milestone`, or in none for nil. The `RequiredChecks` Fact is nil
  for a Card with no open pull request. The last element is the timeline of the Card, its comments and its moves
  (`t:Conductor.Adapters.GitHost.timeline/0`, conductor#740), [] from a Git host that gives none.
  """
  @spec read(String.t(), String.t(), pos_integer() | nil) ::
          {PullRequest.t(), Conductor.Core.Facts.Epic.t(), Comments.t(), RequiredChecks.t() | nil,
           GitHost.timeline()}
  def read(card, body, milestone) do
    {:ok, pull_request} = GitHost.pull_request(card)
    files = files(card, pull_request)
    fact = card |> fact(pull_request, files) |> shipped(body)
    {:ok, comments} = GitHost.discussion(card, fact.number)

    {fact, EpicReader.read(card, milestone, fact.head), Comments.of(card, comments),
     required_checks(card, pull_request, files), (pull_request && pull_request[:timeline]) || []}
  end

  # The checks that the repo's CI files on master require of a pull request that changes `files`, and those that
  # reported on the newest commit (conductor#122, conductor#449), with those that run and the newest end of one
  # (conductor#673). A merged pull request needs none: the merge ends the walk.
  defp required_checks(card, %{number: number, merged: false, base: base} = pull_request, files)
       when is_integer(number) and is_binary(base) do
    [repo, _number] = String.split(card, "#", parts: 2)
    {:ok, required} = GitHost.required_checks(repo, base, files)

    running = pull_request[:running] || []

    %RequiredChecks{
      card: card,
      commit: pull_request.head,
      required: required,
      reported: pull_request[:reported] || [],
      running: Enum.filter(required, &(&1 in running)),
      ended_at: ended_at(required, pull_request[:ended] || %{})
    }
  end

  defp required_checks(_card, _pull_request, _files), do: nil

  # The newest time a required check ended, from the end of each check by its name `ended` (conductor#673); nil for
  # none.
  defp ended_at(required, ended),
    do: required |> Enum.map(&ended[&1]) |> Enum.reject(&is_nil/1) |> Enum.max(fn -> nil end)

  defp fact(card, nil, _files), do: %PullRequest{card: card}

  defp fact(card, %{number: nil, unlinked: unlinked}, _files),
    do: %PullRequest{card: card, unlinked: unlinked}

  defp fact(card, pull_request, files),
    do:
      %PullRequest{
        card: card,
        number: pull_request.number,
        head: pull_request.head,
        ci: pull_request.ci,
        merged: pull_request.merged,
        behind: pull_request[:behind],
        title: pull_request[:title],
        mergeable: pull_request[:mergeable],
        ci_commit: pull_request[:ci_commit],
        merge_commit: pull_request[:merge_commit],
        pushed_at: pull_request[:pushed_at],
        green_at: pull_request[:green_at],
        failed: pull_request[:failed],
        files: files
      }
      |> PullRequest.with_failed_jobs(failed_jobs(card, pull_request))

  # The failed jobs of the red newest commit, each with the Owner step that its log names (conductor#674). The logs of
  # a commit are read once: a later read of the same red commit keeps the jobs of the StateKeeper's Fact. A failed read
  # raises, as each read of the GitHost Sensor does. nil while CI passes or runs.
  defp failed_jobs(card, %{head: head, ci: ci})
       when is_binary(head) and ci in ~w(failure error) do
    case StateKeeper.pull_request(card) do
      %PullRequest{head: ^head, ci: ^ci, failed_jobs: jobs} when is_list(jobs) ->
        jobs

      _unread ->
        {:ok, logs} = GitHost.failed_job_logs(card, head)
        PullRequest.failed_jobs(logs)
    end
  end

  defp failed_jobs(_card, _pull_request), do: nil

  # The statuses of the merge commit, for a merged Card whose text names a smoke test (conductor#514). A failed read
  # raises, as each read of the GitHost Sensor does.
  defp shipped(%PullRequest{merged: true, merge_commit: commit} = fact, body)
       when is_binary(commit) do
    if CardSpec.smoke?(body) do
      {:ok, %{ci: ci, failed: failed}} = GitHost.merge_statuses(fact.card, commit)
      %{fact | merge_ci: ci, merge_failed: failed}
    else
      fact
    end
  end

  defp shipped(fact, _body), do: fact

  # The files that the Card's pull request changes, read once for both Facts. A failed read raises, as each read of the
  # GitHost Sensor does: then the Sensor sends no Fact, and no RequiredChecks Fact leaves out a job on files that
  # Conductor did not read (conductor#449).
  defp files(card, %{number: number}) when is_integer(number) do
    {:ok, files} = GitHost.changed_files(card, number)
    files
  end

  defp files(_card, _pull_request), do: []
end
