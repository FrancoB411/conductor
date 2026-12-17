defmodule Conductor.Adapters.GitHost.Gitea.UpdateBranchTest do
  # dendral/conductor#49: the Gitea Adapter tells a branch behind master, and updates it from master. Recorded on Sat
  # 2026-12-05 with the read token on two throwaway pull requests into the throwaway base branch cassette-49-base
  # (never master), closed after: 277 from cassette-49-behind, which Gitea links to conductor#19, lacked one commit of
  # its base; 278 from cassette-49-conflict, which Gitea links to conductor#15, added a file that the base added too.
  # Both Cards are closed, so the running Conductor reads neither.
  use ExUnit.Case, async: true

  import Conductor.Adapters.GitHost.Gitea.Cassette, only: [with_gitea_stub: 2, requests: 1]

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.Core.Lifecycle.Checks.MasterCurrent

  # The newest commit of cassette-49-base when the cassettes were recorded.
  @master "e94881cc92a1409905a4b7d975dc9408cadf06b5"

  test "reads the newest master commit that the branch of a pull request lacks, and MasterCurrent fails on it" do
    with_gitea_stub("gitea_pull_request_behind", fn ->
      assert {:ok, %{behind: @master, merged: false} = pull_request} =
               Gitea.pull_request("conductor#19")

      assert MasterCurrent.check(%{pull_request: pull_request}) == :fail
    end)
  end

  test "updates the branch of the Card's open pull request from master" do
    with_gitea_stub("gitea_update_branch", fn ->
      assert Gitea.update_branch("conductor#19") == :ok
    end)

    assert [{"POST", uri, _body}] =
             Enum.filter(requests("gitea_update_branch"), &(elem(&1, 0) == "POST"))

    assert uri =~ ~r{/repos/dendral/conductor/pulls/277/update\z}
  end

  test "a branch that Gitea cannot update from master gives the conflict with Gitea's reason" do
    with_gitea_stub("gitea_update_branch_conflict", fn ->
      assert Gitea.update_branch("conductor#15") ==
               {:error, {:conflict, "merge failed because of conflict"}}
    end)
  end

  # Recorded on Sat 2026-12-05 with the reviewer's token: pull request 278 opened again for the recording, and closed
  # after. Its branch lacked the newest commit of its base, and Gitea refused the merge. The other refusal, Gitea's 409
  # "head out of date" on a branch with the newest master, gives `:not_merged` (gitea_test.exs, the head check).
  test "Gitea refuses the merge of a branch behind master, and the error says the branch is behind master" do
    head = "3420b726469a30b3d4193bab4c1287777c063c2c"

    with_gitea_stub("gitea_merge_behind", fn ->
      assert {:error, {:behind_master, ^head, "Gitea answered 405: " <> why}} =
               Gitea.merge("conductor#15", head)

      assert why =~ "Please try again later"
    end)

    assert [{"POST", uri, body}] =
             Enum.filter(requests("gitea_merge_behind"), &(elem(&1, 0) == "POST"))

    assert uri =~ ~r{/repos/dendral/conductor/pulls/278/merge\z}

    # The merge request body is unchanged, so this recorded answer still replays (conductor#390, gitea_test.exs).
    assert body == %{"Do" => "merge", "head_commit_id" => head}
  end

  # Recorded for conductor#108: the open pull request's merge base was the newest commit of master.
  test "a branch with the newest master is behind nothing" do
    with_gitea_stub("gitea_pull_request_cancelled", fn ->
      assert {:ok, %{behind: nil} = pull_request} = Gitea.pull_request("conductor#108")
      assert MasterCurrent.check(%{pull_request: pull_request}) == :pass
    end)
  end

  # dendral/conductor#495: Gitea stores a pull request's `merge_base` some time after a push, so the GitHost asks
  # Gitea's compare API whether the head lacks a master commit, and an update with nothing to merge is done. Each test
  # has its own test org of the Gitea twin.
  describe "a stored merge base that can be old (conductor#495)" do
    setup do
      Twin.new_org()
      card = Twin.add_card()
      Twin.open_pull_request(card, "c0ffee1")
      Twin.ci(card, "success")
      Twin.move_master(card)
      {:ok, %{card: card}}
    end

    test "a branch with the newest master and an old stored merge base is behind nothing", %{
      card: card
    } do
      Twin.merge_master(card, "pushed1")
      Twin.stale_merge_base(card)

      assert {:ok, %{behind: nil, head: "pushed1"} = pull_request} = Gitea.pull_request(card)
      assert MasterCurrent.check(%{pull_request: pull_request}) == :pass
    end

    test "a branch that lacks master is behind the newest master, and MasterCurrent still fails",
         %{card: card} do
      # The twin's master starts at master-0, and another Card's merge made master-1.
      assert {:ok, %{behind: "master-1"} = pull_request} = Gitea.pull_request(card)
      assert MasterCurrent.check(%{pull_request: pull_request}) == :fail

      # The update still runs, and its new commit holds master.
      assert Gitea.update_branch(card) == :ok
      assert {:ok, %{behind: nil, head: "update-1"}} = Gitea.pull_request(card)
    end

    test "a failed compare is an error, not a branch with the newest master", %{card: card} do
      Twin.fail(card, :compare, 500)
      assert {:error, "Gitea answered 500: " <> _why} = Gitea.pull_request(card)
    end

    test "an update that Gitea refuses is done when a fresh read shows the branch holds master",
         %{card: card} do
      Twin.merge_master(card, "pushed1")
      Twin.stale_merge_base(card)

      # The twin answers 500 to an update with nothing to merge, as Gitea did on Wed 2026-12-16.
      assert Gitea.update_branch(card) == :ok
      assert %{head: "pushed1"} = Twin.pull_request(card)
    end

    # conductor#429, folded into this Card: a short Gitea fault on a branch that truly lacks master.
    test "Gitea answers 500 once to the update of a branch behind master: the second send updates it",
         %{
           card: card
         } do
      Twin.fail(card, :update_pull, 500)
      assert Gitea.update_branch(card) == :ok
      assert %{head: "update-1"} = Twin.pull_request(card)
    end

    test "Gitea answers 500 to each send: 3 sends, and the error says that a 500 is no conflict",
         %{
           card: card
         } do
      Twin.fail_times(card, :update_pull, 4, 500)

      assert {:error, "Gitea answered 500: " <> why} = Gitea.update_branch(card)
      assert why =~ "Gitea answers 409 for a conflict, so this is no conflict."

      # 3 sends used 3 of the 4 failures.
      assert Twin.fault(card, :update_pull) == {:times, 1, 500}
      assert %{head: "c0ffee1"} = Twin.pull_request(card)
    end

    test "an answer that is no 5xx is sent once, and keeps its error while the branch lacks master",
         %{
           card: card
         } do
      Twin.fail_times(card, :update_pull, 2, 404)

      assert {:error, "Gitea answered 404: " <> why} = Gitea.update_branch(card)
      refute why =~ "no conflict"
      assert Twin.fault(card, :update_pull) == {:times, 1, 404}
    end

    test "a refused update keeps its error when the fresh read of the pull request fails", %{
      card: card
    } do
      Twin.fail(card, :update_pull, 404)
      # The read before the update passes; the fresh read after the refusal fails.
      Twin.fail_after(card, :timeline, 1, 500)

      assert {:error, "Gitea answered 404: " <> _why} = Gitea.update_branch(card)
    end

    test "a conflict is sent once, and goes to the Engineer as before", %{card: card} do
      Twin.conflict(card)

      assert Gitea.update_branch(card) ==
               {:error, {:conflict, "merge failed because of conflict"}}

      assert %{head: "c0ffee1"} = Twin.pull_request(card)
    end

    test "an update that Gitea refuses keeps its error when the fresh read fails", %{card: card} do
      Twin.merge_master(card, "pushed1")
      Twin.stale_merge_base(card)
      Twin.fail(card, :compare, 500)
      assert {:error, "Gitea answered 500: " <> _why} = Gitea.update_branch(card)
    end

    test "a merge refused while the branch holds master is not behind master", %{card: card} do
      Twin.merge_master(card, "pushed1")
      Twin.stale_merge_base(card)

      assert {:error, {:not_merged, "0ld", _why}} = Gitea.merge(card, "0ld")
    end
  end
end
