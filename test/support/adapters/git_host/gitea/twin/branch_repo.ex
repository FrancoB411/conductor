defmodule Conductor.Adapters.GitHost.Gitea.Twin.BranchRepo do
  @moduledoc """
  A repo with merged and unmerged branches, for the tests of the one-time cleanup (`mix conductor.prune_branches`,
  conductor#390): an origin repo and its clone in a temporary folder. The Gitea twin lists each branch of the origin at
  its commit, as Gitea does, and the Gitea module is the GitHost Adapter of the test.

  Master holds `engineer/1-done` and `docs/2-done`. It lacks `engineer/3-wip`, which has a commit of its own, and
  `roadmap-graph`, which grew from an older master.
  """

  import ExUnit.Callbacks, only: [on_exit: 1]

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin

  @merged ["engineer/1-done", "docs/2-done"]
  @unmerged ["engineer/3-wip", "roadmap-graph"]

  @doc """
  The setup of a test of the cleanup: a new test org of the twin, the Gitea module as the GitHost Adapter, the Mix shell
  that sends each line to the test process (`output/0`), and the repo in `tmp` on the twin's repo `conductor`. Gives
  `%{clone, all, merged, unmerged, commits}`, where `clone` is the git clone that the cleanup reads, and `commits`
  holds the commit of each branch by name. It changes the app's config, so only a test module with `async: false`
  calls it; it puts the old config back after.
  """
  @spec setup!(Path.t()) :: map()
  def setup!(tmp) do
    Twin.new_org()
    host = Application.fetch_env!(:conductor, :git_host)
    shell = Mix.shell()
    Application.put_env(:conductor, :git_host, Gitea)
    Mix.shell(Mix.Shell.Process)

    on_exit(fn ->
      Application.put_env(:conductor, :git_host, host)
      Mix.shell(shell)
    end)

    build!(tmp)
  end

  defp build!(tmp) do
    clone = clone!(tmp)
    history!(clone)
    all = ["master" | @merged ++ @unmerged]

    commits = Map.new(all, &{&1, git!(clone, ["rev-parse", &1])})
    for {branch, commit} <- commits, do: Twin.put_branch("conductor", branch, commit)

    %{clone: clone, all: all, merged: @merged, unmerged: @unmerged, commits: commits}
  end

  # An empty origin repo in `tmp` and its clone.
  defp clone!(tmp) do
    origin = Path.join(tmp, "origin.git")
    clone = Path.join(tmp, "clone")
    File.mkdir_p!(origin)
    git!(origin, ["init", "--quiet", "--bare", "--initial-branch=master"])
    git!(tmp, ["clone", "--quiet", origin, clone])
    clone
  end

  # The commits and branches of the moduledoc, sent to origin.
  defp history!(clone) do
    File.write!(Path.join(clone, "README.md"), "start\n")
    commit!(clone, "start")
    git!(clone, ["branch", "roadmap-graph"])

    for {branch, file} <- [{"engineer/1-done", "one.txt"}, {"docs/2-done", "two.txt"}] do
      work(clone, branch, file)
      git!(clone, ["checkout", "--quiet", "master"])
    end

    for branch <- @merged, do: git!(clone, ["merge", "--quiet", "--no-ff", "-m", "merge", branch])
    work(clone, "engineer/3-wip", "three.txt")
    git!(clone, ["checkout", "--quiet", "roadmap-graph"])
    File.write!(Path.join(clone, "graph.txt"), "graph\n")
    commit!(clone, "graph")
    git!(clone, ["checkout", "--quiet", "master"])
    git!(clone, ["push", "--quiet", "origin", "--all"])
  end

  @doc """
  Writes the approved list of `entries` next to the clone of `repo`, as the Owner approves a dry-run, and gives its
  path. An entry is a branch name, at its commit of `repo.commits`, or `{name, commit}`.
  """
  @spec approve!(map(), [String.t() | {String.t(), String.t()}]) :: Path.t()
  def approve!(repo, entries) do
    path = Path.join(Path.dirname(repo.clone), "approved.txt")

    lines =
      for entry <- entries do
        {name, commit} = if is_binary(entry), do: {entry, repo.commits[entry]}, else: entry
        "#{commit} #{name}\n"
      end

    File.write!(path, ["# The approved list of the test.\n" | lines])
    path
  end

  @doc "The lines that the Mix shell (`Mix.Shell.Process`) printed to the calling process, joined."
  @spec output() :: String.t()
  def output, do: output([])

  defp output(lines) do
    receive do
      {:mix_shell, :info, [line]} -> output([line | lines])
    after
      0 -> lines |> Enum.reverse() |> Enum.join("\n")
    end
  end

  # A branch `name` from the current commit, with one new file.
  defp work(clone, name, file) do
    git!(clone, ["checkout", "--quiet", "-b", name])
    File.write!(Path.join(clone, file), "#{name}\n")
    commit!(clone, name)
  end

  # Git in the temporary folder, with a fixed author, so the test needs no git config of the machine. A git that fails
  # raises.
  defp git!(dir, args) do
    env =
      for key <- ~w(AUTHOR COMMITTER), name <- ~w(NAME EMAIL), do: {"GIT_#{key}_#{name}", "test"}

    {out, 0} = System.cmd("git", ["-C", dir | args], env: env, stderr_to_stdout: true)
    String.trim(out)
  end

  defp commit!(dir, message) do
    git!(dir, ["add", "."])
    git!(dir, ["commit", "--quiet", "-m", message])
  end
end
