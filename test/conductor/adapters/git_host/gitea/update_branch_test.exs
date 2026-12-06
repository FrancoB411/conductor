defmodule Conductor.Adapters.GitHost.Gitea.UpdateBranchTest do
  # dendral/conductor#49: the Gitea Adapter tells a branch behind master, and updates it from master. Recorded on Sat
  # 2026-12-05 with the read token on two throwaway pull requests into the throwaway base branch cassette-49-base
  # (never master), closed after: 277 from cassette-49-behind, which Gitea links to conductor#19, lacked one commit of
  # its base; 278 from cassette-49-conflict, which Gitea links to conductor#15, added a file that the base added too.
  # Both Cards are closed, so the running Conductor reads neither.
  use ExUnit.Case, async: true

  import Conductor.Adapters.GitHost.Gitea.Cassette, only: [with_gitea_stub: 2, requests: 1]

  alias Conductor.Adapters.GitHost.Gitea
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

  # Recorded for conductor#108: the open pull request's merge base was the newest commit of master.
  test "a branch with the newest master is behind nothing" do
    with_gitea_stub("gitea_pull_request_cancelled", fn ->
      assert {:ok, %{behind: nil} = pull_request} = Gitea.pull_request("conductor#108")
      assert MasterCurrent.check(%{pull_request: pull_request}) == :pass
    end)
  end
end
