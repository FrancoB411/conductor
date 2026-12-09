defmodule Conductor.WorkspaceGitTest do
  # conductor#385: the guard of the test helper fails a run whose tests changed the git state of the workspace.
  use ExUnit.Case, async: true

  import Conductor.TestGit

  alias Conductor.WorkspaceGit

  @moduletag :tmp_dir

  # A clone of an origin with two commits.
  defp clone(tmp) do
    work = Path.join(tmp, "work")
    git!(tmp, ["init", "--quiet", "--initial-branch=master", work])
    File.write!(Path.join(work, "a.txt"), "1\n")
    commit!(work, "one")
    File.write!(Path.join(work, "a.txt"), "2\n")
    commit!(work, "two")
    clone = Path.join(tmp, "clone")
    git!(tmp, ["clone", "--quiet", "file://" <> work, clone])
    clone
  end

  test "zero: a folder in no git repo has no state, and no change" do
    # The tmp_dir of a test lies inside the workspace repo, so this folder lies in the tmp folder of the system.
    dir = Path.join(System.tmp_dir!(), "conductor-385-#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    on_exit(fn -> File.rm_rf!(dir) end)
    assert WorkspaceGit.state(dir) == nil
    assert WorkspaceGit.changes(nil, nil) == []
  end

  test "one: a repo that nothing changes has no change", %{tmp_dir: tmp} do
    clone = clone(tmp)
    before = WorkspaceGit.state(clone)
    assert %{head: head, refs: refs, shallow: nil} = before
    assert head =~ ~r/\A[0-9a-f]{40}\z/
    assert MapSet.member?(refs, "refs/heads/master #{head}")
    git!(clone, ["status"])
    assert WorkspaceGit.changes(before, WorkspaceGit.state(clone)) == []
  end

  test "exception: a shallow fetch of master, as Playwright made on CI, is a change", %{
    tmp_dir: tmp
  } do
    clone = clone(tmp)
    before = WorkspaceGit.state(clone)
    master = git!(clone, ["rev-parse", "origin/master"])
    git!(clone, ["fetch", "--quiet", "origin", master, "--depth=1"])

    assert [change] = WorkspaceGit.changes(before, WorkspaceGit.state(clone))
    assert change =~ "shallow file"
    assert change =~ master
  end

  test "many: a moved HEAD and a new ref are two changes", %{tmp_dir: tmp} do
    clone = clone(tmp)
    before = WorkspaceGit.state(clone)
    git!(clone, ["checkout", "--quiet", "--detach", "HEAD~1"])
    git!(clone, ["branch", "other"])

    assert [head, refs] = WorkspaceGit.changes(before, WorkspaceGit.state(clone))
    assert head =~ "moved HEAD"
    assert refs =~ "changed the refs: +refs/heads/other "
  end
end
