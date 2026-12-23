defmodule Conductor.Features.Conductor19Test do
  # dendral/conductor#19: Conductor's merge is proven against the real Gitea. Each step replays a merge recorded once
  # with the reviewer's token on throwaway pull request 184, from cassette-branch into cassette-master (never master).
  # The Engineer of conductor#160 pushed commit A, then commit B, recorded the merge at A (refused), then the merge at B
  # (merged), and deleted both branches after. Its body's first line, `Closes #19`, makes Gitea link it to conductor#19,
  # a closed Card in Done, and Conductor merges only the pull request that Gitea links (conductor#160).
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: each step names the Gitea module as the GitHost in the app's config
  # (Conductor.Adapters.GitHost.Gitea.Cassette.with_gitea/2).
  use Cabbage.Feature, async: false, file: "conductor-19.feature"

  import Conductor.Adapters.GitHost.Gitea.Cassette, only: [with_gitea: 2, read: 1]

  alias Conductor.Commands.MergePullRequest
  alias Conductor.Scope

  # The two commits of cassette-branch: the older one and the newest one.
  @older "b19f879dc7daf057d3f96c5f29d69b1734cea95f"
  @newest "1c37893abcdee6491443bcdca230627d3021d1f5"

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    :ok
  end

  # The Card of the throwaway pull request: Gitea links it to the Card with `closes`.
  defgiven ~r/^a pull request of a Card in the Conductor project, whose newest commit is A\z/,
           _,
           _ do
    {:ok, %{card: "conductor#19", commit_a: @newest, cassette: "gitea_merge_ok"}}
  end

  defgiven ~r/^a pull request of a Card in the Conductor project, whose newest commit is B\z/,
           _,
           _ do
    {:ok, %{card: "conductor#19", commit_a: @older, cassette: "gitea_merge_refused_head"}}
  end

  defwhen ~r/^the MergePullRequest Command runs for commit A\z/, _, %{
    card: card,
    commit_a: commit_a,
    cassette: cassette
  } do
    result =
      with_gitea(cassette, fn ->
        MergePullRequest.run(Scope.system(), %{card: card, head: commit_a})
      end)

    {:ok, %{result: result}}
  end

  defthen ~r/^Gitea merges the pull request\z/, _, %{
    result: result,
    commit_a: commit_a,
    cassette: cassette
  } do
    assert result == :ok
    assert {200, %{"head_commit_id" => ^commit_a}} = merge_post(cassette)
  end

  defthen ~r/^Gitea does not merge the pull request, and the Command stops with a reason that names commit A\z/,
          _,
          %{result: result, commit_a: commit_a, cassette: cassette} do
    # The read shows the newer commit, so Conductor sends no merge (conductor#728).
    assert result == {:cancel, {:head_moved, commit_a, @newest}}

    # Gitea refused the recorded merge for its head check, which still guards a push between the read and the merge.
    assert {409, %{"head_commit_id" => ^commit_a}} = merge_post(cassette)
  end

  # The status of Gitea's answer to the one merge request of the cassette, and the body of that request.
  defp merge_post(cassette) do
    [interaction] =
      Enum.filter(read(cassette)["interactions"], &(&1["request"]["method"] == "POST"))

    {interaction["response"]["status"], interaction["request"]["body_json"]}
  end
end
