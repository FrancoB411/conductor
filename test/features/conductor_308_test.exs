defmodule Conductor.Features.Conductor308Test do
  # dendral/conductor#308: a merge that Gitea refuses because master moved between Conductor's read of the pull request
  # and its merge updates the branch from master at once (decision 20261205235729, item 4), and does not wait for an
  # Oban retry. Each scenario drives the real Gitea Adapter through the Gitea twin
  # (test/support/adapters/git_host/gitea/twin.ex), as conductor_49_test.exs does: `Twin.race_merge/1` moves master
  # between the read and the merge, as a merge of another Card in the same second does.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config.
  use Cabbage.Feature, async: false, file: "conductor-308.feature"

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

  # Scenario: Master moves during the merge

  defgiven ~r/^the pull request of a Card is current with master when Conductor reads it\z/,
           _,
           _ do
    {:ok, %{card: current_card()}}
  end

  defgiven ~r/^another merge moves master before Conductor's merge\z/, _, %{card: card} do
    Twin.race_merge(card)
    enqueue(card, "c0ffee1")
    :ok
  end

  defwhen ~r/^Gitea refuses Conductor's merge\z/, _, _ do
    drain()
    :ok
  end

  defthen ~r/^Conductor updates the Card's branch from master\z/, _, %{card: card} do
    # The update gives the branch a merge commit of the new master.
    assert %{merged: false, head: "update-1"} = Twin.pull_request(card)
  end

  defthen ~r/^the merge job is completed\z/, _, %{card: card} do
    assert job_states(card) == ["completed"]
  end

  # Scenario: Another refusal stays an error

  defgiven ~r/^the pull request of a Card is current with master\z/, _, _ do
    {:ok, %{card: current_card()}}
  end

  defwhen ~r/^Gitea refuses the merge for another reason\z/, _, %{card: card} do
    # The job names an older commit, and Gitea's head check refuses it.
    enqueue(card, "0ld")
    drain()
    :ok
  end

  defthen ~r/^the merge job fails with the refusal of Gitea\z/, _, %{card: card} do
    assert [%{state: "retryable", errors: [error]}] = jobs(card)
    assert error["error"] =~ "not_merged"
    assert error["error"] =~ "head out of date"
    assert %{merged: false, head: "c0ffee1"} = Twin.pull_request(card)
  end

  # A Card on the Board whose open pull request is at c0ffee1, from the newest master.
  defp current_card do
    card = Twin.add_card("race-#{System.unique_integer([:positive])}")
    Twin.open_pull_request(card, "c0ffee1")
    card
  end

  defp enqueue(card, head),
    do:
      :ok =
        ObanUniqueJob.enqueue(
          %{command: :merge_pull_request, card: card, fingerprint: head, head: head},
          "A test enqueues it."
        )

  defp job_states(card), do: Enum.map(jobs(card), & &1.state)

  defp jobs(card),
    do:
      Repo.all(
        from(job in Oban.Job,
          where: fragment("json_extract(?, '$.card')", job.args) == ^card,
          where: fragment("json_extract(?, '$.command')", job.args) == "merge_pull_request",
          order_by: job.id,
          select: %{state: job.state, errors: job.errors}
        )
      )

  defp drain, do: Oban.drain_queue(queue: :default)
end
