defmodule Conductor.Runtime.Deploy.Failed do
  @moduledoc """
  The failed-commit file `deploy-failed` (`Conductor.Runtime.Deploy.Copy.failed_file/0`): the last commit that failed
  its Deploy (conductor#40), and what the TechLead's to-do list shows of it (conductor#213;
  docs/decisions/20261205053641-a-failed-deploy-is-one-to-do-item.md).

  - `record/4` writes the commit, the failed step, the first `error_chars` (2,000) characters of the error, and the last
    `error_chars` bytes of the build log of the copy (`Conductor.Runtime.Deploy.Decision.failed_text/5`).
  - `report/0` hands the failed Deploy to the StateKeeper as a `DeployFailed` Fact, or one with no commit when the file
    names none, and gives the commit, which the check skips. The check of Deploy calls it at each pass and after each
    failure.
  - `clear/0` deletes the file when a Deploy passes, and hands the StateKeeper a Fact with no commit.
  - A file that exists but cannot be read is logged at each check; the StateKeeper keeps the last failed Deploy.

  **Bound:** one file of at most about 4 KB. **Remover:** a Deploy that passes deletes it, and a failed Deploy writes it
  new.
  """

  require Logger

  alias Conductor.Core.Facts.DeployFailed
  alias Conductor.Runtime.Deploy.Copy
  alias Conductor.Runtime.Deploy.Decision
  alias Conductor.Runtime.StateKeeper

  @doc """
  Records that `commit` failed its Deploy in `copy` at `step`, because of `why`, with the end of the build log of
  `copy`. A Deploy writes the file new, so it holds the last failed commit only. It writes a new file and renames it
  over the old one, so a reader never reads half of it.
  """
  @spec record(Copy.t(), String.t(), String.t(), String.t()) :: :ok
  # The paths come from the app's config, never from a Card or a user.
  # sobelow_skip ["Traversal.FileModule"]
  def record(copy, commit, step, why) do
    max = Copy.config(:error_chars)
    tail = tail(Copy.build_log(copy), max)
    path = Copy.failed_file()
    File.write!(path <> ".new", Decision.failed_text(commit, step, why, tail, max))
    File.rename!(path <> ".new", path)
  end

  # The last `bytes` bytes of the file at `path`, with a character that the cut split replaced; "" for no file.
  # sobelow_skip ["Traversal.FileModule"]
  defp tail(path, bytes) do
    case File.open(path, [:read, :binary]) do
      {:ok, file} ->
        {:ok, size} = :file.position(file, :eof)
        {:ok, _at} = :file.position(file, max(size - bytes, 0))
        text = IO.binread(file, bytes)
        :ok = File.close(file)
        if is_binary(text), do: String.replace_invalid(text), else: ""

      {:error, _reason} ->
        ""
    end
  end

  @doc """
  Hands the failed Deploy of the file to the StateKeeper, for the TechLead's to-do list, and gives its commit, or nil
  when the file names none. A StateKeeper that does not answer, as during its restart, gets it at the next call.
  """
  @spec report() :: String.t() | nil
  def report do
    case read() do
      {:ok, failed} ->
        fact = struct(DeployFailed, failed)
        hand(fact)
        fact.commit

      {:error, reason} ->
        Logger.warning(
          "deploy: the failed-commit file was not read: #{inspect(reason)}; the StateKeeper keeps the last failed Deploy"
        )

        nil
    end
  end

  defp hand(fact) do
    StateKeeper.update(fact)
  catch
    :exit, reason ->
      Logger.warning(
        "deploy: the StateKeeper did not take the failed Deploy: #{inspect(reason, limit: 10)}"
      )
  end

  @doc """
  Deletes the file and hands the StateKeeper a `DeployFailed` Fact with no commit: a Deploy that passed ends the last
  failure, so the TechLead's to-do list no longer shows it.
  """
  @spec clear() :: :ok
  # sobelow_skip ["Traversal.FileModule"]
  def clear do
    _ = File.rm(Copy.failed_file())
    _no_commit = report()
    :ok
  end

  # The failed Deploy of the file (`Decision.read_failed/1`), an empty map for no file, or the reason of a failed read.
  # sobelow_skip ["Traversal.FileModule"]
  defp read do
    case File.read(Copy.failed_file()) do
      {:ok, text} -> {:ok, Decision.read_failed(text)}
      {:error, :enoent} -> {:ok, %{}}
      {:error, reason} -> {:error, reason}
    end
  end
end
