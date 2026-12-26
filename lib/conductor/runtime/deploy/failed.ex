defmodule Conductor.Runtime.Deploy.Failed do
  @moduledoc """
  The failed-commit file `deploy-failed` (`Conductor.Runtime.Deploy.Copy.failed_file/0`): the last commit that failed
  its Deploy (conductor#40), and what the TechLead's to-do list shows of it (conductor#213;
  docs/decisions/20261205053641-a-failed-deploy-is-one-to-do-item.md).

  - `record/5` writes the commit, the failed step, the kind of the failure, the count of the tries, the time, the first
    `error_chars` (2,000) characters of the error, and the last `error_chars` bytes of the build log of the copy
    (`Conductor.Runtime.Deploy.Decision.failed_text/2`). The file holds the count, so a restart keeps it
    (conductor#783).
  - `report/0` hands the failed Deploy to the StateKeeper as a `DeployFailed` Fact, or one with no commit when the file
    names none, and gives the failed Deploy for `Decision.decide/2`. The check of Deploy calls it at each pass and after
    each failure. A commit that Deploy tries again gives no Fact, so the to-do list and the change failure rate hold
    only a commit that failed for good (conductor#783). The StateKeeper keeps an older failed Deploy until then.
  - `clear/0` deletes the file when a Deploy passes, and hands the StateKeeper a Fact with no commit.
  - A file that exists but cannot be read is logged at each check; the StateKeeper keeps the last failed Deploy.

  **Bound:** one file of at most about 4 KB. **Remover:** a Deploy that passes deletes it, and a failed Deploy writes it
  new.
  """

  require Logger

  alias Conductor.Adapters.Shell
  alias Conductor.Core.Facts.DeployFailed
  alias Conductor.Runtime.Deploy.Copy
  alias Conductor.Runtime.Deploy.Decision
  alias Conductor.Runtime.StateKeeper

  @doc """
  Records that `commit` failed its Deploy in `copy` at `step`, because of `why`, with the end of the build log of
  `copy`. A failure of the kind `:out_of_time` also names the load of the workstation. When the file holds the same
  commit, its count of the tries goes up by one. A Deploy writes the file new, so it holds the last failed commit only.
  It writes a new file and renames it over the old one, so a reader never reads half of it.
  """
  @spec record(Copy.t(), String.t(), String.t(), String.t(), Decision.kind()) :: :ok
  def record(copy, commit, step, why, kind \\ :failed) do
    tail = tail(Copy.build_log(copy), Copy.config(:error_chars))

    write(%{
      commit: commit,
      step: step,
      kind: kind,
      tries: tries(commit),
      at: nil,
      error: error(kind, why),
      log_tail: tail
    })
  end

  # The paths come from the app's config, never from a Card or a user.
  # sobelow_skip ["Traversal.FileModule"]
  defp write(failed) do
    path = Copy.failed_file()
    File.write!(path <> ".new", Decision.failed_text(failed, Copy.config(:error_chars)))
    File.rename!(path <> ".new", path)
  end

  # The count of this try of `commit`: one more than the file holds for the same commit.
  defp tries(commit) do
    case read() do
      {:ok, %{commit: ^commit, tries: tries}} -> tries + 1
      _other_commit_or_none -> 1
    end
  end

  defp error(:out_of_time, why), do: "#{why}; the load of the workstation was #{Shell.load()}"
  defp error(:failed, why), do: why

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
  Hands the failed Deploy of the file to the StateKeeper, for the TechLead's to-do list, when Deploy never tries its
  commit again, and gives the failed Deploy for `Decision.decide/2`, or nil when the file names none. A StateKeeper that
  does not answer, as during its restart, gets it at the next call.

  The first call after a try that ran out of time writes the time of the StateKeeper into the file: the wait for the
  next try starts then. While the StateKeeper has no time, no wait ends.
  """
  @spec report() :: Decision.failed() | nil
  def report do
    case read() do
      {:ok, %{commit: commit, kind: kind, tries: tries} = failed} ->
        if Decision.final?(failed), do: hand(struct(DeployFailed, failed))
        %{commit: commit, kind: kind, tries: tries, waited: waited(failed, clock())}

      {:ok, _no_file} ->
        hand(%DeployFailed{})
        nil

      {:error, reason} ->
        Logger.warning(
          "deploy: the failed-commit file was not read: #{inspect(reason)}; the StateKeeper keeps the last failed Deploy"
        )

        nil
    end
  end

  # The seconds from the last try to `now`, the time of the StateKeeper; it starts the wait of a try with no time yet.
  defp waited(%{kind: :failed}, _now), do: 0
  defp waited(_failed, nil), do: 0

  defp waited(%{at: nil} = failed, now) do
    write(%{failed | at: now})
    0
  end

  defp waited(%{at: at}, now), do: now - at

  # The time of the last Clock Fact in Unix seconds, or nil before the first one or while the StateKeeper does not
  # answer, as `Conductor.Runtime.ObanUniqueJob.Log` reads it.
  defp clock do
    StateKeeper.now()
  rescue
    RuntimeError -> nil
  catch
    :exit, _reason -> nil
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
