defmodule Conductor.Features.Conductor729Test do
  # dendral/conductor#729: Conductor names its own version. Scenario 1 builds the real Docs with `mix docs` into a
  # temporary folder and reads the version that the README page shows. Scenario 2 runs the check of the version test
  # (test/architecture/version_newer_than_release_test.exs) on a small clone.
  # The version of mix.exs goes up with each release, so scenario 1 takes 0.2.1 or a newer one.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: false, file: "conductor-729.feature"

  import ExUnit.CaptureIO

  alias Conductor.{ReleaseVersion, TestGit}

  @moduletag :tmp_dir
  # Scenario 1 runs `mix docs`.
  @moduletag {:timeout, :timer.minutes(2)}

  # Scenario: The Docs show the next release

  defgiven ~r/^the newest release tag is v(?<release>\S+)\z/, %{release: release}, %{tmp_dir: tmp} do
    {:ok, %{clone: clone(tmp, release)}}
  end

  defwhen ~r/^a reader opens the Docs of master\z/, _, %{tmp_dir: tmp} do
    docs = Path.join(tmp, "docs")

    capture_io(:stderr, fn ->
      capture_io(fn -> Mix.Task.rerun("docs", ["--output", docs, "--formatter", "html"]) end)
    end)

    shown =
      docs
      |> Path.join("readme.html")
      |> File.read!()
      |> LazyHTML.from_document()
      |> LazyHTML.query(".sidebar-projectVersion")
      |> LazyHTML.text()
      |> String.trim()

    {:ok, %{shown: shown}}
  end

  defthen ~r/^they show the version (?<next>\S+)\z/, %{next: next}, %{shown: shown, clone: clone} do
    assert "v" <> version = shown
    assert version == to_string(Application.spec(:conductor, :vsn))
    assert Version.compare(version, next) != :lt, "the Docs show #{shown}, older than v#{next}"
    assert :ok = ReleaseVersion.check(next, clone)
  end

  # Scenario: A release forgets the version

  defgiven ~r/^the version in mix.exs is not newer than the newest release tag\z/, _, %{
    tmp_dir: tmp
  } do
    {:ok, %{clone: clone(tmp, "0.2.0"), version: "0.1.0"}}
  end

  defgiven ~r/^the commit of master is not the commit of that tag\z/, _, %{clone: clone} do
    TestGit.git!(clone, ["commit", "--quiet", "--allow-empty", "-m", "after the release"])
    assert TestGit.git!(clone, ["tag", "--points-at", "HEAD"]) == ""
  end

  defwhen ~r/^CI runs the version test\z/, _, %{clone: clone, version: version} do
    {:ok, %{result: ReleaseVersion.check(version, clone)}}
  end

  defthen ~r/^the test fails and names both versions\z/, _, %{result: result} do
    assert {:error, why} = result
    assert why =~ "0.1.0" and why =~ "v0.2.0"
  end

  defp clone(tmp, release) do
    clone = Path.join(tmp, "clone")
    File.mkdir_p!(clone)
    TestGit.git!(clone, ["init", "--quiet"])
    TestGit.git!(clone, ["commit", "--quiet", "--allow-empty", "-m", "the release"])
    TestGit.git!(clone, ["tag", "v" <> release])
    clone
  end
end
