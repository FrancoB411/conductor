defmodule Conductor.TestGit do
  @moduledoc """
  Git in a temporary folder, for the tests that build a repo and run the real steps of CI on it (conductor#368,
  conductor#376). Each commit has a fixed author, so a test needs no git config of the machine.
  """

  @env [
    {"GIT_AUTHOR_NAME", "ci"},
    {"GIT_AUTHOR_EMAIL", "ci@example.com"},
    {"GIT_COMMITTER_NAME", "ci"},
    {"GIT_COMMITTER_EMAIL", "ci@example.com"}
  ]

  @doc "The environment that gives each commit the fixed author."
  def env, do: @env

  @doc "Runs git in `dir` and returns its trimmed output; a git that fails raises."
  def git!(dir, args) do
    {out, 0} = System.cmd("git", ["-C", dir | args], env: @env, stderr_to_stdout: true)
    String.trim(out)
  end

  @doc "Commits each file of `dir` and returns the new commit."
  def commit!(dir, message) do
    git!(dir, ["add", "."])
    git!(dir, ["commit", "--quiet", "-m", message])
    git!(dir, ["rev-parse", "HEAD"])
  end
end
