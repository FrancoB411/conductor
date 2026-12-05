defmodule Conductor.Runtime.Deploy.Decision do
  @moduledoc """
  The pure decisions of Deploy (conductor#40), with no process and no I/O: what to do with the newest master commit,
  the text of the failed-commit file and its read, and the steps of the Deploy of a commit.
  """

  @typedoc "What Deploy does with the newest master commit."
  @type decision :: :idle | :skip | {:deploy, String.t()} | {:replace, String.t()}

  # The line of the failed-commit file above the end of the build log.
  @tail_line "--- the end of the build log ---"

  @doc """
  What Deploy does with the newest master commit `master`, from the commit this copy runs, the commit that failed its
  last Deploy, and the commit of a Deploy that runs (nil when none runs):

  - **skip:** a Deploy of master runs, or master failed its last Deploy. A broken commit is built and tested once.
  - **replace:** a Deploy of an older commit runs (conductor#214). It stops at its next step, and the check decides
    again with no Deploy, so master goes live, and an older commit never goes live after a newer one.
  - **idle:** master is the commit this copy runs.
  - **deploy:** any other commit.

      iex> alias Conductor.Runtime.Deploy.Decision
      iex> Decision.decide(%{running: "a", failed: nil, job: nil}, "a")
      :idle
      iex> Decision.decide(%{running: "a", failed: nil, job: nil}, "b")
      {:deploy, "b"}
      iex> Decision.decide(%{running: "a", failed: "b", job: nil}, "b")
      :skip
      iex> Decision.decide(%{running: "a", failed: nil, job: "b"}, "b")
      :skip
      iex> Decision.decide(%{running: "a", failed: nil, job: "b"}, "c")
      {:replace, "c"}
  """
  @spec decide(
          %{running: String.t(), failed: String.t() | nil, job: String.t() | nil},
          String.t()
        ) :: decision()
  def decide(%{job: master}, master), do: :skip
  def decide(%{job: job}, master) when job != nil, do: {:replace, master}
  def decide(%{running: master}, master), do: :idle
  def decide(%{failed: master}, master), do: :skip
  def decide(_known, master), do: {:deploy, master}

  @doc ~S"""
  The text of the failed-commit file (conductor#213): the commit on the first line, the failed step on the second, then
  the error, cut at `max` characters, then the end of the build log under a line of its own. `tail` is that end, which
  the caller cuts at `max` bytes.

      iex> Conductor.Runtime.Deploy.Decision.failed_text("abc", "build", "mix compile failed with exit 1\n", "== Compilation error\n", 2000)
      "abc\nbuild\nmix compile failed with exit 1\n--- the end of the build log ---\n== Compilation error\n"
      iex> Conductor.Runtime.Deploy.Decision.failed_text("abc", "smoke test", "0123456789", "", 4)
      "abc\nsmoke test\n0123 ... (cut at 4 characters; the build log of the copy holds all of it)\n--- the end of the build log ---\n"
  """
  @spec failed_text(String.t(), String.t(), String.t(), String.t(), pos_integer()) :: String.t()
  def failed_text(commit, step, error, tail, max) do
    error = String.trim(error)

    error =
      if String.length(error) > max,
        do:
          String.slice(error, 0, max) <>
            " ... (cut at #{max} characters; the build log of the copy holds all of it)",
        else: error

    "#{commit}\n#{step}\n#{error}\n#{@tail_line}\n#{tail}"
  end

  @doc ~S"""
  The failed Deploy that the text of the failed-commit file names: its commit, step, error and log tail
  (`failed_text/5`). A text of the form before conductor#213 (the commit, then the error) gives the error's first line
  as the step and no log tail.

      iex> alias Conductor.Runtime.Deploy.Decision
      iex> Decision.read_failed(Decision.failed_text("abc", "build", "mix compile failed", "out\n", 2000))
      %{commit: "abc", step: "build", error: "mix compile failed", log_tail: "out\n"}
      iex> Decision.read_failed("abc\nmix compile failed\n")
      %{commit: "abc", step: "mix compile failed", error: "", log_tail: ""}
  """
  @spec read_failed(String.t()) :: %{
          commit: String.t(),
          step: String.t(),
          error: String.t(),
          log_tail: String.t()
        }
  def read_failed(text) do
    [commit, step, rest] = Enum.take(String.split(text, "\n", parts: 3) ++ ["", ""], 3)
    [error, tail] = Enum.take(String.split(rest, "\n#{@tail_line}\n", parts: 2) ++ [""], 2)
    %{commit: commit, step: step, error: String.trim(error), log_tail: tail}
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
