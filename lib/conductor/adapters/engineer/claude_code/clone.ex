defmodule Conductor.Adapters.Engineer.ClaudeCode.Clone do
  @moduledoc """
  The clone of one Card for the Claude Code Engineer (`engineer/claude_code.ex`): the command that makes it, and its
  removal when the Engineer ends (conductor#58).

  The removal judges the work by what the clone pushed: a change that is not committed, or a commit that no branch of
  the remote holds, is work that is not pushed, and the clone stays, with a warning. It never compares the commit IDs
  of the clone with those of the merge, so a rebase does not keep a clone. With no such work, it removes the clone's
  trust entry from the settings file of Claude Code, then the clone.

  **Bound:** one clone `<folder>/<repo>-<n>` for each Card whose Engineer runs, and each clone that holds work that is
  not pushed. A clone with its `deps` and `_build` holds about 250 MB (Fri 2026-12-04). After 1,000 Card runs, with 10
  running Engineers, the folder holds 10 clones, 2.5 GB, and the clones that stayed (guides/architecture/capacity.md).

  **Remover:** `remove/2`, at the Stop of the Engineer. No remover deletes a clone that stayed for its work: the
  warning asks a person to push or delete it.
  """

  alias Conductor.Adapters.Engineer.ClaudeCode.Programs
  alias Conductor.Adapters.Engineer.ClaudeCode.Settings

  require Logger

  @doc "The command that clones `source` into `dir`, in a list; an empty list when `dir` holds a clone already."
  @spec commands(String.t(), Path.t()) :: [Programs.command()]
  def commands(source, dir),
    do: if(clone?(dir), do: [], else: [{:git, ["clone", "--quiet", source, dir]}])

  @doc """
  Removes the clone `dir` and its trust entry in the settings file at `settings`, unless the clone holds work that is
  not pushed. A folder that holds no clone, or none at all, gives `:ok` with no change but the trust entry.
  """
  @spec remove(Path.t(), Path.t()) :: :ok | {:error, term()}
  # The path comes from the app's config and the Card's repo and number, never from a user.
  # sobelow_skip ["Traversal.FileModule"]
  def remove(dir, settings) do
    case unpushed(dir) do
      :none ->
        with :ok <- Settings.forget_clone(settings, Path.expand(dir)) do
          {:ok, _removed} = File.rm_rf(dir)
          :ok
        end

      {:work, what} ->
        Logger.warning("The clone #{dir} holds work that is not pushed, so it stays: #{what}")
        :ok
    end
  end

  # `:none` when `dir` holds no clone, or a clone whose work is all pushed; else the work that is not pushed.
  defp unpushed(dir) do
    if clone?(dir) do
      # The git folder of the clone by name, so git never reads a repo above a clone that it cannot read.
      git = ["--git-dir", Path.join(dir, ".git"), "--work-tree", dir]

      with {:ok, ""} <- Programs.run({:git, git ++ ["status", "--porcelain"]}),
           {:ok, ""} <-
             Programs.run({:git, git ++ ["log", "--branches", "--not", "--remotes", "--oneline"]}) do
        :none
      else
        {:ok, out} -> {:work, String.trim(out)}
        {:error, reason} -> {:work, inspect(reason)}
      end
    else
      :none
    end
  end

  defp clone?(dir), do: File.dir?(Path.join(dir, ".git"))
end
