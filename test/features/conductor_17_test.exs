defmodule Conductor.Features.Conductor17Test do
  # dendral/conductor#17: Conductor reads a real Card from its Gitea project and merges its pull request.
  # Each step replays answers recorded once from the real Gitea (test/cassettes/gitea_*.json), with no network.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper is a named process, and each step names the Gitea module as the GitHost in the app's
  # config (Conductor.Adapters.GitHost.Gitea.Cassette.with_gitea/2).
  use Cabbage.Feature, async: false, file: "conductor-17.feature"

  import Conductor.Adapters.GitHost.Gitea.Cassette, only: [with_gitea: 2, requests: 1]

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.BoardActions
  alias Conductor.Commands.MergePullRequest
  alias Conductor.Core.Facts.PullRequest
  alias Conductor.Inputs.Sensors
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Scope
  alias Conductor.StateKeeperReads

  # Commit A of throwaway pull request 184, which Gitea links to conductor#19, from cassette-branch into
  # cassette-master: the Engineer of conductor#160 pushed commit B after it, then recorded the merge at A with the
  # reviewer's token.
  @commit_a "b19f879dc7daf057d3f96c5f29d69b1734cea95f"

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    :ok
  end

  # Scenario: Conductor reads the column of a Card

  defgiven ~r/^a Card in the Build column of the Conductor project\z/, _, _ do
    {:ok,
     %{card: "conductor#17", sensor: &BoardActions.read_column/1, cassette: "gitea_column_build"}}
  end

  defwhen ~r/^a Sensor reads the Card\z/, _, %{card: card, sensor: sensor, cassette: cassette} do
    :ok = with_gitea(cassette, fn -> sensor.(card) end)
    :ok
  end

  defthen ~r/^Conductor shows the column Build\z/, _, %{card: card} do
    assert StateKeeperReads.facts(card).column == "Build"
  end

  # Scenario: Conductor reads the pull request of a Card

  defgiven ~r/^a Card whose pull request says "Closes" the Card in its first line, and whose CI passed\z/,
           _,
           _ do
    {:ok,
     %{
       card: "conductor#15",
       sensor: &Sensors.GitHost.read/1,
       cassette: "gitea_pull_request_merged"
     }}
  end

  defthen ~r/^Conductor shows the pull request with its newest commit and the CI result success\z/,
          _,
          %{card: card} do
    # conductor#15 was merged in pull request 16, whose body's first line is "Closes dendral/conductor#15": Gitea links
    # it to the Card with `closes`.
    assert %PullRequest{
             number: 16,
             head: "5f2993ba3c06477a55c7603467fdb48cdcbd599f",
             ci: "success",
             merged: true
           } = StateKeeperReads.facts(card).pull_request
  end

  # Scenario: A Card with no pull request

  defgiven ~r/^a Card of the Conductor project with no pull request\z/, _, _ do
    {:ok,
     %{card: "conductor#70", sensor: &Sensors.GitHost.read/1, cassette: "gitea_pull_request_none"}}
  end

  defthen ~r/^Conductor shows that the Card has no pull request\z/, _, %{card: card} do
    assert StateKeeperReads.facts(card).pull_request == %PullRequest{card: card}
  end

  # Scenario: Conductor merges at the commit that CI checked

  defgiven ~r/^a Card whose pull request passed CI at commit A\z/, _, _ do
    {:ok, %{card: "conductor#19", head: @commit_a, cassette: "gitea_merge_refused_head"}}
  end

  defwhen ~r/^the Engineer pushes commit B, and then the MergePullRequest Command runs for commit A\z/,
          _,
          %{card: card, head: head, cassette: cassette} do
    {:ok, %{result: with_gitea(cassette, fn -> run_merge(card, head) end)}}
  end

  defthen ~r/^Gitea does not merge the pull request, and the Command returns an error that names the commit\z/,
          _,
          %{result: result, head: head, cassette: cassette} do
    assert {:error, {:not_merged, ^head, _why}} = result
    assert [{"POST", uri, body}] = Enum.filter(requests(cassette), &(elem(&1, 0) == "POST"))
    assert uri =~ ~r{/repos/dendral/conductor/pulls/\d+/merge\z}
    assert body["head_commit_id"] == head
  end

  # Scenario: Conductor never merges a Card of another project

  defgiven ~r/^a Card on the Cards board of the harness\z/, _, _ do
    {:ok, %{card: "harness#564", cassette: "gitea_merge_other_project"}}
  end

  # The Adapter refuses the merge. The MergePullRequest Command then puts the Card in Draft for the Owner's approval
  # (conductor#49, scenario 2), so this scenario runs the Adapter's merge.
  defwhen ~r/^the GitHost Adapter's merge runs for it\z/, _, %{card: card, cassette: cassette} do
    {:ok, %{result: with_gitea(cassette, fn -> Gitea.merge(card, "c0ffee1") end)}}
  end

  defthen ~r/^Conductor merges nothing, and the error names the project\z/, _, %{
    result: result,
    cassette: cassette
  } do
    assert result == {:error, {:not_in_project, "Conductor"}}
    assert Enum.all?(requests(cassette), &(elem(&1, 0) == "GET"))
  end

  defp run_merge(card, head), do: MergePullRequest.run(Scope.system(), %{card: card, head: head})
end
