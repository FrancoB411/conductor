defmodule Conductor.Runtime.Deploy.RollBack do
  @moduledoc """
  RollBack (conductor#211, guides/architecture/ui-and-operations.md, section 4,
  docs/decisions/20261205201009-rollback-in-the-old-copy.md): the watch of the new copy by the old copy, for
  `watch_secs` (5 minutes) after the hand-over. The Lock of the old copy (`Conductor.Runtime.Deploy.Lock`) looks once
  at each try of its Poller (`look/1`):

  - **ended:** the watch time passed, so the new copy is good. The old copy exits, and a later exit of the new copy
    starts no RollBack.
  - **try:** the new copy took the lock (the lock file names it and its commit), or its server process is gone. A
    free lock now means that the new copy crashed, so the Lock tries to take the lock back. A lock that is still held
    keeps the watch going.
  - **wait:** the new copy has not taken the lock yet and still runs: a free lock is the gap of the hand-over.

  When the Lock takes the lock back, `record/3` stops what is left of the new copy, and writes its commit to the
  failed-commit file (`Conductor.Runtime.Deploy.Failed`) with the step `after the hand-over`. So the check of the old
  copy skips the bad commit, and the TechLead's to-do list shows it.

  **Bound:** one look per `take_every` (1 s) for `watch_secs`, then the watch ends; it keeps one small map and writes
  only the failed-commit file, whose bound `Conductor.Runtime.Deploy.Copy` states.
  """

  alias Conductor.Adapters.Shell
  alias Conductor.Runtime.Deploy.Copy
  alias Conductor.Runtime.Deploy.Failed

  @typedoc "The new copy that takes the lock at a hand-over: its name, its commit and the OS pid of its server."
  @type new_copy :: %{copy: Copy.t(), commit: String.t(), pid: pos_integer()}

  @typedoc "The watch of `new`: its length in seconds, its end in monotonic milliseconds, and if `new` took the lock."
  @type t :: %{new: new_copy(), secs: non_neg_integer(), until: integer(), seen: boolean()}

  @doc "Starts the watch of the new copy `new`, now, for `watch_secs`."
  @spec watch(new_copy()) :: t()
  def watch(new) do
    secs = Copy.config(:watch_secs)
    %{new: new, secs: secs, until: now() + secs * 1000, seen: false}
  end

  @doc "One look at the new copy: `:ended`, `:try` or `:wait`, with the watch to keep."
  @spec look(t()) :: {:ended | :try | :wait, t()}
  def look(%{new: new} = watch) do
    watch = %{watch | seen: watch.seen or lock_line() == "#{new.copy} #{new.commit}"}

    cond do
      now() >= watch.until -> {:ended, watch}
      watch.seen or not Shell.alive?(new.pid) -> {:try, watch}
      true -> {:wait, watch}
    end
  end

  @doc """
  The old copy `copy` at `commit` took the lock back: stops what is left of the new copy, records its commit as
  failed, and gives why.
  """
  @spec record(t(), Copy.t(), String.t()) :: String.t()
  def record(%{new: new} = watch, copy, commit) do
    :ok = Shell.stop(new.pid)
    after_secs = watch.secs - div(max(watch.until - now(), 0), 1000)

    why =
      "#{new.copy} exited #{after_secs} s after the hand-over, within the watch time of #{watch.secs} s; " <>
        "#{copy} took the lock back at #{commit} (RollBack)"

    Failed.record(new.copy, new.commit, "after the hand-over", why)
    why
  end

  # The line of the lock file: the copy that took the lock last, and its commit; "" when there is none.
  # The path comes from the app's config, never from a Card or a user.
  # sobelow_skip ["Traversal.FileModule"]
  defp lock_line do
    case File.read(Copy.lock_file()) do
      {:ok, text} -> String.trim(text)
      {:error, _} -> ""
    end
  end

  defp now, do: System.monotonic_time(:millisecond)
end
