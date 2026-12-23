defmodule Conductor.Architecture.VersionNewerThanReleaseTest do
  # conductor#729: the version of master is newer than the newest release. The first test reads the version and the
  # release tags of this clone, with no network; the checkout of CI holds the tags (fetch-depth: 0). The other tests
  # run the same check on small clones.
  use ExUnit.Case, async: true

  alias Conductor.{ReleaseVersion, TestGit}

  @moduletag :tmp_dir

  # ExUnit reads a skip before it runs the test, so the check also runs here, where the file compiles. ExUnit prints the
  # reason of a skip only with --trace, so this prints it in each run.
  with {:skip, why} <-
         ReleaseVersion.check(to_string(Application.spec(:conductor, :vsn)), File.cwd!()) do
    IO.puts("The version test skips: #{why}.")
    @tag skip: why
  end

  test "the version of Conductor is newer than the newest release, or this commit is its release" do
    assert ReleaseVersion.check(to_string(Application.spec(:conductor, :vsn)), File.cwd!()) == :ok
  end

  test "zero: a clone with no release tag skips, and says why", %{tmp_dir: tmp} do
    clone(tmp, [])
    assert {:skip, why} = ReleaseVersion.check("0.2.1", tmp)
    assert why =~ "no release tag"

    TestGit.git!(tmp, ["tag", "nightly"])
    TestGit.git!(tmp, ["tag", "v-next"])
    assert {:skip, _why} = ReleaseVersion.check("0.2.1", tmp)
  end

  test "one: the version of a release on an older commit fails, and names both", %{tmp_dir: tmp} do
    clone(tmp, ["v0.2.0"])
    TestGit.git!(tmp, ["commit", "--quiet", "--allow-empty", "-m", "after the release"])

    assert {:error, why} = ReleaseVersion.check("0.2.0", tmp)
    assert why =~ "version 0.2.0" and why =~ "tag is v0.2.0"
    assert {:error, _why} = ReleaseVersion.check("0.1.0", tmp)
    assert :ok = ReleaseVersion.check("0.2.1", tmp)
  end

  test "boundary: the commit of the release passes with its own version only", %{tmp_dir: tmp} do
    clone(tmp, ["v0.2.0"])
    assert :ok = ReleaseVersion.check("0.2.0", tmp)
    assert {:error, _why} = ReleaseVersion.check("0.1.0", tmp)
  end

  test "many: the newest release is the highest version, not the last in the alphabet",
       %{tmp_dir: tmp} do
    clone(tmp, ["v0.9.0", "v0.10.0", "v0.2.0"])
    assert {:error, why} = ReleaseVersion.check("0.9.1", tmp)
    assert why =~ "v0.10.0"
    assert :ok = ReleaseVersion.check("0.10.1", tmp)
  end

  test "exception: a git that fails gives no pass", %{tmp_dir: tmp} do
    assert_raise MatchError, fn -> ReleaseVersion.check("0.2.1", Path.join(tmp, "no-clone")) end
  end

  defp clone(dir, tags) do
    TestGit.git!(dir, ["init", "--quiet"])
    TestGit.git!(dir, ["commit", "--quiet", "--allow-empty", "-m", "a commit"])
    for tag <- tags, do: TestGit.git!(dir, ["tag", tag])
  end
end
