defmodule Conductor.Architecture.PublishGithubKeyNeverLoggedTest do
  @moduledoc """
  No secret in a log (conductor#398). The GitHub key of the job publish-github comes only from the Actions secret, and
  only through the environment of its push step. `scripts/publish-github.exs` gives it to git as an HTTP header in git's
  environment: never in a URL, an argument, a git config file or a line of output. The log of CI is public to each
  reader of the repo, so the test runs the script with a stand-in key and reads its whole output.
  """
  use ExUnit.Case, async: true

  import Conductor.TestGit

  @moduletag :tmp_dir

  @workflow ".gitea/workflows/publish-github.yml"
  @script Path.expand("scripts/publish-github.exs")
  @secret "GH_MIRROR_TOKEN"
  # "\x24" is a dollar sign: Gitea's fill changes every dollar sign in test/**.
  @from_secret "\x24{{ secrets.#{@secret} }}"

  test "the key comes only from the Actions secret, through the env of the push step" do
    text = File.read!(@workflow)
    steps = text |> YamlElixir.read_from_string!() |> get_in(["jobs", "publish-github", "steps"])
    [push] = Enum.filter(steps, &(&1["name"] == "Push master to GitHub"))

    assert push["env"] == %{@secret => @from_secret}
    refute push["run"] =~ @secret
    # The workflow names the secret once: in that env. No other line reads or prints it.
    assert length(String.split(text, "secrets.#{@secret}")) == 2

    for path <- Path.wildcard(".gitea/workflows/*.{yml,yaml}"), path != @workflow do
      refute File.read!(path) =~ "secrets.#{@secret}", "#{path} reads the GitHub key"
    end
  end

  test "the script pushes with the key and prints it nowhere", %{tmp_dir: tmp} do
    key = "github_pat_stand_in_" <> Base.encode16(:crypto.strong_rand_bytes(8))
    {ci, github} = repos!(tmp)

    {out, code} =
      System.cmd("elixir", [@script, github],
        cd: ci,
        env: [{@secret, key}, {"GIT_TRACE", "1"}, {"GIT_CURL_VERBOSE", "1"} | env()],
        stderr_to_stdout: true
      )

    assert code == 0, out
    assert git!(github, ["rev-parse", "master"]) == git!(ci, ["rev-parse", "HEAD"])

    encoded = Base.encode64("x-access-token:" <> key)

    for text <- [
          out,
          File.read!(Path.join(ci, ".git/config")),
          File.read!(Path.join(github, "config"))
        ] do
      refute text =~ key
      refute text =~ encoded
    end
  end

  test "the script with no key pushes nothing and names the missing secret", %{tmp_dir: tmp} do
    {ci, github} = repos!(tmp)
    before = git!(github, ["rev-parse", "master"])

    {out, code} =
      System.cmd("elixir", [@script, github],
        cd: ci,
        env: [{@secret, ""} | env()],
        stderr_to_stdout: true
      )

    assert code == 1
    assert out =~ @secret
    assert git!(github, ["rev-parse", "master"]) == before
  end

  # A checkout whose master is one commit ahead of the master of a bare GitHub repo.
  defp repos!(tmp) do
    ci = Path.join(tmp, "ci")
    github = Path.join(tmp, "github.git")
    git!(tmp, ["init", "--quiet", "--initial-branch=master", ci])
    File.write!(Path.join(ci, "README.md"), "# A repo\n")
    commit!(ci, "first")
    git!(tmp, ["clone", "--quiet", "--bare", ci, github])
    File.write!(Path.join(ci, "app.py"), "print(1)\n")
    commit!(ci, "a merge")
    {ci, github}
  end
end
