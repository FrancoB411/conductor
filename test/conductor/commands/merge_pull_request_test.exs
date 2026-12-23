defmodule Conductor.Commands.MergePullRequestTest do
  # dendral/conductor#728: "A merge of an old commit ends with no second try". The Command cancels its job when the
  # branch has a newer commit than the one the merge names. It drives the real Gitea Adapter through the Gitea twin.
  # Not async: the test names the Gitea module as the GitHost Adapter in the app's config.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.Commands.MergePullRequest
  alias Conductor.Runtime.CommandJobs
  alias Conductor.Runtime.ObanUniqueJob
  alias Conductor.Runtime.StateKeeper.StopTable
  alias Conductor.Scope

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    card = Twin.add_card("old-#{System.unique_integer([:positive])}")
    Twin.open_pull_request(card, "c0ffee1")
    {:ok, card: card}
  end

  test "a merge of an old commit stops, and its reason names both commits", %{card: card} do
    Twin.push(card, "c0ffee2", "")

    assert MergePullRequest.run(Scope.system(), %{card: card, head: "c0ffee1"}) ==
             {:cancel, {:head_moved, "c0ffee1", "c0ffee2"}}
  end

  test "Oban cancels the job of an old commit, also at its second try, and no failed Command stays",
       %{card: card} do
    # As on conductor#715: the first try failed, and the branch moved before the second one.
    Twin.fail(card, :merge, 500)

    :ok =
      ObanUniqueJob.enqueue(
        %{command: :merge_pull_request, card: card, fingerprint: "c0ffee1", head: "c0ffee1"},
        "A test enqueues it."
      )

    drain()
    assert [%{state: "retryable"}] = CommandJobs.of(card, "merge_pull_request")
    assert %{^card => %{command: "merge_pull_request"}} = failed()

    Twin.push(card, "c0ffee2", "")
    Twin.move_master(card)
    drain()
    drain()

    assert [%{state: "cancelled", attempt: 2}] = CommandJobs.of(card, "merge_pull_request")
    refute is_map_key(failed(), card)
    assert %{merged: false, head: "c0ffee2"} = Twin.pull_request(card)
  end

  defp failed do
    {:ok, failed} = StopTable.failed_cards([])
    failed
  end

  defp drain, do: Oban.drain_queue(queue: :default, with_scheduled: true)
end
