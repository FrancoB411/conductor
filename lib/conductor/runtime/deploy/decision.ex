defmodule Conductor.Runtime.Deploy.Decision do
  @moduledoc """
  The pure decisions of Deploy (conductor#40), with no process and no I/O: what to do with the newest master commit,
  the text of the failed-commit file and its read, and the steps of the Deploy of a commit.
  """

  @typedoc "What Deploy does with the newest master commit."
  @type decision :: :idle | :skip | {:deploy, String.t()} | {:replace, String.t()}

  @typedoc """
  The kind of a failure (conductor#783): `:out_of_time` when a time limit of the Deploy ended it, which says nothing
  about the commit, or `:failed` when a step, the smoke test or the new copy itself failed.
  """
  @type kind :: :failed | :out_of_time

  @typedoc "The commit of the failed-commit file, its kind, its tries, and the seconds since the last try ended."
  @type failed :: %{commit: String.t(), kind: kind(), tries: pos_integer(), waited: integer()}

  @typedoc """
  What the failed-commit file holds of a failed Deploy. `at` is the time, in Unix seconds, from which the next try of a
  commit that ran out of time waits, nil before the wait starts and for the kind `:failed`.
  """
  @type failure :: %{
          commit: String.t(),
          step: String.t(),
          kind: kind(),
          tries: pos_integer(),
          at: integer() | nil,
          error: String.t(),
          log_tail: String.t()
        }

  # The bound of the tries of a commit that runs out of time: at most this many, at least this many seconds apart.
  @tries 3
  @wait_secs 600

  # The words of each kind in the failed-commit file.
  @kinds %{failed: "failed", out_of_time: "out of time"}

  # The line of the failed-commit file above the end of the build log.
  @tail_line "--- the end of the build log ---"

  @doc """
  The commit of master that Deploy takes (conductor#777): the newest one of `commits` whose CI passed, and never one that
  is older than `running`, the commit that this copy runs. `commits` holds the newest commits of master, the newest first.
  With no such commit, it is `running`, so Deploy does nothing.

      iex> commits = [%{sha: "d", ci: "pending"}, %{sha: "c", ci: "success"}, %{sha: "b", ci: "success"}]
      iex> Conductor.Runtime.Deploy.Decision.newest_green(commits, "a")
      "c"
      iex> Conductor.Runtime.Deploy.Decision.newest_green(commits, "c")
      "c"
      iex> Conductor.Runtime.Deploy.Decision.newest_green([%{sha: "d", ci: "failure"}, %{sha: "c", ci: "success"}], "d")
      "d"
  """
  @spec newest_green(
          [
            %{
              required(:sha) => String.t(),
              required(:ci) => String.t() | nil,
              optional(atom()) => term()
            }
          ],
          String.t()
        ) :: String.t()
  def newest_green(commits, running) do
    commits
    |> Enum.take_while(&(&1.sha != running))
    |> Enum.find_value(running, &if(&1.ci == "success", do: &1.sha))
  end

  @doc """
  What Deploy does with the newest green master commit `master` (`newest_green/2`), from the commit this copy
  runs, the failed Deploy of the failed-commit file (nil for none), and the commit of a Deploy that runs (nil when none runs):

  - **skip:** a Deploy of master runs, or master failed its last Deploy. A broken commit is built and tested once: its
    kind is `:failed`. A commit of the kind `:out_of_time` waits #{@wait_secs} seconds for its next try, and has at
    most #{@tries} tries (conductor#783).
  - **replace:** a Deploy of an older commit runs (conductor#214). It stops at its next step, and the check decides
    again with no Deploy, so master goes live, and an older commit never goes live after a newer one.
  - **idle:** master is the commit this copy runs.
  - **deploy:** any other commit, and a commit that ran out of time, when its wait ended and it has a try left.

      iex> alias Conductor.Runtime.Deploy.Decision
      iex> Decision.decide(%{running: "a", failed: nil, job: nil}, "a")
      :idle
      iex> Decision.decide(%{running: "a", failed: nil, job: nil}, "b")
      {:deploy, "b"}
      iex> failed = %{commit: "b", kind: :failed, tries: 1, waited: 600}
      iex> Decision.decide(%{running: "a", failed: failed, job: nil}, "b")
      :skip
      iex> late = %{commit: "b", kind: :out_of_time, tries: 1, waited: 600}
      iex> Decision.decide(%{running: "a", failed: late, job: nil}, "b")
      {:deploy, "b"}
      iex> Decision.decide(%{running: "a", failed: %{late | waited: 599}, job: nil}, "b")
      :skip
      iex> Decision.decide(%{running: "a", failed: %{late | tries: 3}, job: nil}, "b")
      :skip
      iex> Decision.decide(%{running: "a", failed: nil, job: "b"}, "b")
      :skip
      iex> Decision.decide(%{running: "a", failed: nil, job: "b"}, "c")
      {:replace, "c"}
  """
  @spec decide(
          %{running: String.t(), failed: failed() | nil, job: String.t() | nil},
          String.t()
        ) :: decision()
  def decide(%{job: master}, master), do: :skip
  def decide(%{job: job}, master) when job != nil, do: {:replace, master}
  def decide(%{running: master}, master), do: :idle

  def decide(%{failed: %{commit: master} = failed}, master),
    do: if(not final?(failed) and failed.waited >= @wait_secs, do: {:deploy, master}, else: :skip)

  def decide(_known, master), do: {:deploy, master}

  @doc """
  True when Deploy never tries the failed commit again: it failed, or it ran out of time #{@tries} times.

      iex> alias Conductor.Runtime.Deploy.Decision
      iex> for kind <- [:failed, :out_of_time], tries <- [1, 2, 3], do: Decision.final?(%{kind: kind, tries: tries})
      [true, true, true, false, false, true]
  """
  @spec final?(%{:kind => kind(), :tries => pos_integer(), optional(atom()) => term()}) ::
          boolean()
  def final?(%{kind: kind, tries: tries}), do: kind == :failed or tries >= @tries

  @doc ~S"""
  The text of the failed-commit file (conductor#213): the commit on the first line, the failed step on the second, the
  kind of the failure, the count of the tries and, once the wait for the next try started, its time on the third
  (conductor#783), then the error, cut at `max` characters, then the end of the build log under a line of its own.

      iex> alias Conductor.Runtime.Deploy.Decision
      iex> failed = %{commit: "abc", step: "build", kind: :failed, tries: 1, at: nil, error: "mix compile failed with exit 1\n", log_tail: "== Compilation error\n"}
      iex> Decision.failed_text(failed, 2000)
      "abc\nbuild\nfailed, try 1\nmix compile failed with exit 1\n--- the end of the build log ---\n== Compilation error\n"
      iex> Decision.failed_text(%{failed | kind: :out_of_time, tries: 2, at: 1_798_304_880, error: "0123456789", log_tail: ""}, 4)
      "abc\nbuild\nout of time, try 2, 2026-12-26T17:08:00Z\n0123 ... (cut at 4 characters; the build log of the copy holds all of it)\n--- the end of the build log ---\n"
  """
  @spec failed_text(failure(), pos_integer()) :: String.t()
  def failed_text(failed, max) do
    error = String.trim(failed.error)

    error =
      if String.length(error) > max,
        do:
          String.slice(error, 0, max) <>
            " ... (cut at #{max} characters; the build log of the copy holds all of it)",
        else: error

    at = if failed.at, do: ", " <> DateTime.to_iso8601(DateTime.from_unix!(failed.at)), else: ""
    kind = "#{@kinds[failed.kind]}, try #{failed.tries}#{at}"
    "#{failed.commit}\n#{failed.step}\n#{kind}\n#{error}\n#{@tail_line}\n#{failed.log_tail}"
  end

  @doc ~S"""
  The failed Deploy that the text of the failed-commit file names (`failed_text/2`). A text with no line of the kind,
  as Conductor wrote it before conductor#783, gives the kind `:failed`, one try and no time. A text of the form before
  conductor#213 (the commit, then the error) gives the error's first line as the step and no log tail.

      iex> alias Conductor.Runtime.Deploy.Decision
      iex> failed = %{commit: "abc", step: "build", kind: :out_of_time, tries: 2, at: 1_798_304_880, error: "too long", log_tail: "out\n"}
      iex> Decision.read_failed(Decision.failed_text(failed, 2000)) == failed
      true
      iex> Decision.read_failed("abc\nbuild\nmix compile failed\n--- the end of the build log ---\nout\n")
      %{commit: "abc", step: "build", kind: :failed, tries: 1, at: nil, error: "mix compile failed", log_tail: "out\n"}
      iex> Decision.read_failed("abc\nmix compile failed\n")
      %{commit: "abc", step: "mix compile failed", kind: :failed, tries: 1, at: nil, error: "", log_tail: ""}
  """
  @spec read_failed(String.t()) :: failure()
  def read_failed(text) do
    [commit, step, rest] = Enum.take(String.split(text, "\n", parts: 3) ++ ["", ""], 3)
    {kind, rest} = read_kind(rest)
    [error, tail] = Enum.take(String.split(rest, "\n#{@tail_line}\n", parts: 2) ++ [""], 2)
    Map.merge(kind, %{commit: commit, step: step, error: String.trim(error), log_tail: tail})
  end

  # The kind, the tries and the time of the line of the kind, and the text after that line.
  defp read_kind(rest) do
    case Regex.run(~r/\A(failed|out of time), try ([1-9]\d*)(?:, (\S+))?\n(.*)\z/s, rest) do
      [_line, word, tries, at, rest] ->
        kind = if word == @kinds.out_of_time, do: :out_of_time, else: :failed
        {%{kind: kind, tries: String.to_integer(tries), at: read_time(at)}, rest}

      nil ->
        {%{kind: :failed, tries: 1, at: nil}, rest}
    end
  end

  defp read_time(at) do
    case DateTime.from_iso8601(at) do
      {:ok, at, _offset} -> DateTime.to_unix(at)
      {:error, _reason} -> nil
    end
  end

  @doc """
  The steps of the Deploy of `commit`, in order, each with the name of its part: the `checkout` steps with the commit
  in place of `:commit`, the `build` steps, then the `migrate` command (conductor#188). A failure names the part of its
  step (conductor#213).

      iex> Conductor.Runtime.Deploy.Decision.steps("abc", [["git", "checkout", :commit]], [["mix", "release"]], ["bin/c", "eval", "m()"])
      [{"checkout", ["git", "checkout", "abc"]}, {"build", ["mix", "release"]}, {"migrate", ["bin/c", "eval", "m()"]}]
  """
  @spec steps(String.t(), [[String.t() | :commit]], [[String.t()]], [String.t()]) :: [
          {String.t(), [String.t()]}
        ]
  def steps(commit, checkout, build, migrate) do
    checkout =
      Enum.map(checkout, fn step ->
        {"checkout", Enum.map(step, &if(&1 == :commit, do: commit, else: &1))}
      end)

    checkout ++ Enum.map(build, &{"build", &1}) ++ [{"migrate", migrate}]
  end
end
