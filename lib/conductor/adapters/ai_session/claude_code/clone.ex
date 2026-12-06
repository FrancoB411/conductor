defmodule Conductor.Adapters.AISession.ClaudeCode.Clone do
  @moduledoc """
  The clone of one Card for the Claude Code Engineer (`ai_session/claude_code.ex`): the command that makes it, and its
  removal when the Engineer ends (conductor#58).

  The removal judges the work by what the clone pushed: a change that is not committed, or a commit that no branch of
  the remote holds, is work that is not pushed, and the clone stays, with a warning. It never compares the commit IDs
  of the clone with those of the merge, so a rebase does not keep a clone. With no such work, it removes the clone's
  trust entry from the settings file of Claude Code, then the clone.

  `file_facts/3` gives the facts of one file that the Engineer's tool call names: inside the clone, and ignored by git
  there (`ClaudeCode.FileFacts`, conductor#126).

  The Card's Linux user makes the clone in its home, and reads it for work that is not pushed (conductor#107):
  `ClaudeCode.stop/1` then removes the user with its home and clone. `remove/2` removes the clone of an Engineer that a
  copy of Conductor before conductor#107 started in the Engineer folder.

  **Bound:** one clone `<home>/<repo>-<n>` for each Card whose Engineer runs, and each clone that holds work that is
  not pushed. A clone with its `deps` and `_build` holds about 250 MB (Fri 2026-12-04). After 1,000 Card runs, with 10
  running Engineers, the folder holds 10 clones, 2.5 GB, and the clones that stayed (guides/architecture/capacity.md).

  **Remover:** the removal of the Card's Linux user (`ClaudeCode.CardUser.delete/1`), or `remove/2`, at the Stop of the
  Engineer. No remover deletes a clone that stayed for its work: the
  warning asks a person to push or delete it.
  """

  alias Conductor.Adapters.AISession.ClaudeCode.CardUser
  alias Conductor.Adapters.AISession.ClaudeCode.FileFacts
  alias Conductor.Adapters.AISession.ClaudeCode.Programs
  alias Conductor.Adapters.AISession.ClaudeCode.SessionUser
  alias Conductor.Adapters.AISession.ClaudeCode.Settings

  require Logger

  @doc """
  The command that clones `source` into `dir` as `user`, in a list; an empty list when `dir` holds a clone
  already.
  """
  @spec commands(String.t(), Path.t(), SessionUser.t()) :: [Programs.command()]
  def commands(source, dir, user) do
    if clone?(dir, user),
      do: [],
      else: [SessionUser.command(user, {:git, ["clone", "--quiet", source, dir]})]
  end

  @doc "The file facts of `path` in the clone `dir`, as its Linux user `user` reads them (`ClaudeCode.FileFacts`)."
  @spec file_facts(Path.t(), String.t(), SessionUser.t()) ::
          Conductor.Adapters.AISession.file_facts()
  def file_facts(dir, path, user), do: FileFacts.of(dir, path, user)

  @doc """
  Removes the clone `dir` of `user`, unless the clone holds work that is not pushed. For a Card's Linux user, it
  removes the user with its home and clone (`CardUser.delete/1`). For the Linux user of Conductor, it removes the trust
  entry of the clone in the settings file at `settings`, then the clone. A folder that holds no clone, or none at all,
  gives `:ok`.
  """
  @spec remove(Path.t(), SessionUser.t(), Path.t()) :: :ok | {:error, term()}
  def remove(dir, user, settings) do
    case unpushed(dir, user) do
      :none ->
        removed(dir, user, settings)

      {:work, what} ->
        Logger.warning("The clone #{dir} holds work that is not pushed, so it stays: #{what}")
        :ok
    end
  end

  defp removed(_dir, {:card, card}, _settings), do: CardUser.delete(card)

  # The path comes from the app's config and the Card's repo and number, never from a user.
  # sobelow_skip ["Traversal.FileModule"]
  defp removed(dir, :conductor, settings) do
    with :ok <- Settings.forget_clone(settings, Path.expand(dir)) do
      {:ok, _removed} = File.rm_rf(dir)
      :ok
    end
  end

  # `:none` when `dir` holds no clone, or a clone whose work is all pushed; else `{:work, what}`, the work that is not
  # pushed. `user` reads the clone.
  defp unpushed(dir, user) do
    if clone?(dir, user) do
      # The git folder of the clone by name, so git never reads a repo above a clone that it cannot read.
      git = ["--git-dir", Path.join(dir, ".git"), "--work-tree", dir]

      with {:ok, ""} <- SessionUser.run(user, {:git, git ++ ["status", "--porcelain"]}),
           {:ok, ""} <-
             SessionUser.run(
               user,
               {:git, git ++ ["log", "--branches", "--not", "--remotes", "--oneline"]}
             ) do
        :none
      else
        {:ok, out} -> {:work, String.trim(out)}
        {:error, reason} -> {:work, inspect(reason)}
      end
    else
      :none
    end
  end

  defp clone?(dir, user), do: SessionUser.dir?(user, Path.join(dir, ".git"))
end
