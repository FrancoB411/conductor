defmodule Conductor.Features.Conductor307Test do
  # dendral/conductor#307: a Command whose goal is done succeeds (decision 20261205235729, item 3). A merge or an update
  # that finds the Card's pull request merged ends as a success, so no job of a Done Card retries for days; a Card with
  # no pull request stops the merge at once. Each scenario drives the real Gitea Adapter through the Gitea twin
  # (test/support/adapters/git_host/gitea/twin.ex), as conductor_49_test.exs does.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config.
  use Cabbage.Feature, async: false, file: "conductor-307.feature"

  import Ecto.Query, only: [from: 2]

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.Runtime.ObanUniqueJob
  alias Conductor.Runtime.Storage.Repo

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    :ok
  end

  # Scenario: A merge finds its pull request merged

  defgiven ~r/^a merge job of a Card at an old commit\z/, _, _ do
    card = card_with_pull()
    enqueue(:merge_pull_request, card, "c0ffee1")
    {:ok, %{card: card, command: "merge_pull_request"}}
  end

  defgiven ~r/^Gitea merged the Card's pull request at a newer commit\z/, _, %{card: card} do
    # A newer job, of the newer head, merged the pull request before the old job ran.
    Twin.push(card, "c0ffee2", "")
    Twin.owner_merges(card)
    :ok
  end

  defwhen ~r/^Oban runs the merge job\z/, _, _ do
    drain()
    :ok
  end

  defthen ~r/^the job is completed\z/, _, %{card: card, command: command} do
    assert job_states(card, command) == ["completed"]
    assert %{merged: true} = Twin.pull_request(card)
  end

  # Scenario: A merge that Gitea did but answered 500

  defgiven ~r/^Gitea answered 500 to the merge of a Card and merged its pull request\z/, _, _ do
    card = card_with_pull()
    Twin.fail(card, :merge, 500)
    enqueue(:merge_pull_request, card, "c0ffee1")
    drain()
    assert job_states(card, "merge_pull_request") == ["retryable"]

    # Gitea merged the pull request in the same second as its 500.
    Twin.owner_merges(card)
    {:ok, %{card: card, command: "merge_pull_request"}}
  end

  defwhen ~r/^Oban runs the merge job again\z/, _, _ do
    Oban.drain_queue(queue: :default, with_scheduled: true)
    :ok
  end

  # Scenario: An update finds its pull request merged

  defgiven ~r/^an update job of a Card whose pull request is merged\z/, _, _ do
    card = card_with_pull()
    Twin.owner_merges(card)
    enqueue(:update_branch, card, "c0ffee1")
    {:ok, %{card: card, command: "update_branch"}}
  end

  defwhen ~r/^Oban runs the update job\z/, _, _ do
    drain()
    :ok
  end

  # Scenario: A Card with no pull request

  defgiven ~r/^a merge job of a Card that has no pull request\z/, _, _ do
    card = Twin.add_card("nopull-#{System.unique_integer([:positive])}")
    enqueue(:merge_pull_request, card, "c0ffee1")
    {:ok, %{card: card}}
  end

  defthen ~r/^the job is cancelled\z/, _, %{card: card} do
    assert job_states(card, "merge_pull_request") == ["cancelled"]
    assert Twin.pull_request(card) == nil
  end

  # A Card on the Board whose open pull request is at c0ffee1.
  defp card_with_pull do
    card = Twin.add_card("merged-#{System.unique_integer([:positive])}")
    Twin.open_pull_request(card, "c0ffee1")
    card
  end

  defp enqueue(command, card, head),
    do:
      :ok =
        ObanUniqueJob.enqueue(
          %{command: command, card: card, fingerprint: head, head: head},
          "A test enqueues it."
        )

  defp job_states(card, command),
    do:
      Repo.all(
        from(job in Oban.Job,
          where: fragment("json_extract(?, '$.card')", job.args) == ^card,
          where: fragment("json_extract(?, '$.command')", job.args) == ^command,
          order_by: job.id,
          select: job.state
        )
      )

  defp drain, do: Oban.drain_queue(queue: :default)
end
