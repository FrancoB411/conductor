defmodule Conductor.Adapters.GitHost.FileReadContractTest do
  # dendral/conductor#310: the Checked rule of the Stop hook (Conductor.Inputs.OutputScan) reads each cited file at
  # master, and takes `commit: nil` as no file of a repo. This test runs the same file read of the Gitea Adapter over
  # a recorded real Gitea answer and over the Gitea twin, and proves both give the same answer: a file gives its text
  # and a commit, and a missing file and a missing repo give no commit, not an error. The recorded answers are
  # test/cassettes/gitea_file.json and gitea_file_none.json (Fri 2026-12-04), each a read-only call.
  # gitea_file_no_repo.json was built on Mon 2026-12-07 from a read-only read of the real Gitea, since the Engineer's
  # session held no Gitea token to record with: the read with no token answered 404 `{"message": "not found"}`, and the
  # Gitea MCP server's read with a token answered "not found" too. The twin contract (conductor_63_test) checks the
  # fields of the same answers.
  use ExUnit.Case, async: true

  import Conductor.Adapters.GitHost.Gitea.Cassette, only: [with_gitea_stub: 2]

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin

  setup do
    Twin.new_org()
    Twin.add_card()
    :ok
  end

  test "a file at master gives its text and the commit that last changed it" do
    Twin.commit_file("conductor", "ROADMAP-GRAPH.md", "# Roadmap Graph\n")

    real =
      with_gitea_stub("gitea_file", fn ->
        Gitea.file("conductor", "master", "ROADMAP-GRAPH.md")
      end)

    twin = Gitea.file("conductor", "master", "ROADMAP-GRAPH.md")

    for answer <- [real, twin] do
      assert {:ok, %{text: text, commit: commit}} = answer
      assert text =~ "# Roadmap Graph"
      assert is_binary(commit)
    end
  end

  test "a file that master lacks gives no commit" do
    real =
      with_gitea_stub("gitea_file_none", fn ->
        Gitea.file("conductor", "master", "NO-SUCH-FILE.md")
      end)

    twin = Gitea.file("conductor", "master", "NO-SUCH-FILE.md")

    assert real == {:ok, %{text: "", commit: nil}}
    assert twin == real
  end

  test "a file of a repo that does not exist gives no commit, not an error" do
    real =
      with_gitea_stub("gitea_file_no_repo", fn ->
        Gitea.file("nosuchrepo", "master", "README.md")
      end)

    twin = Gitea.file("nosuchrepo", "master", "README.md")

    assert real == {:ok, %{text: "", commit: nil}}
    assert twin == real
  end
end
