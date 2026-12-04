defmodule Conductor.Runtime.Deploy.Decision do
  @moduledoc """
  The pure decisions of Deploy (conductor#40), with no process and no I/O: what to do with the newest master commit,
  the text of the failed-commit file, and the steps of the Deploy of a commit.
  """

  @typedoc "What Deploy does with the newest master commit."
  @type decision :: :idle | :skip | {:deploy, String.t()}

  @doc """
  What Deploy does with the newest master commit `master`, from the commit this copy runs, the commit that failed its
  last Deploy, and the commit of a Deploy that runs (nil when none runs):

  - **idle:** master is the commit this copy runs.
  - **skip:** master failed its last Deploy, or a Deploy runs. A broken commit is built and tested once; a newer commit
    waits until the Deploy that runs ends.
  - **deploy:** any other commit.

      iex> alias Conductor.Runtime.Deploy.Decision
      iex> Decision.decide(%{running: "a", failed: nil, job: nil}, "a")
      :idle
      iex> Decision.decide(%{running: "a", failed: nil, job: nil}, "b")
      {:deploy, "b"}
      iex> Decision.decide(%{running: "a", failed: "b", job: nil}, "b")
      :skip
      iex> Decision.decide(%{running: "a", failed: nil, job: "b"}, "c")
      :skip
  """
  @spec decide(
          %{running: String.t(), failed: String.t() | nil, job: String.t() | nil},
          String.t()
        ) :: decision()
  def decide(%{running: master}, master), do: :idle
  def decide(%{failed: master}, master), do: :skip
  def decide(%{job: job}, _master) when job != nil, do: :skip
  def decide(_known, master), do: {:deploy, master}

  @doc """
  The text of the failed-commit file: the commit on the first line, then the error, cut at `max` characters.

      iex> Conductor.Runtime.Deploy.Decision.failed_text("abc", "mix compile failed\\n", 2000)
      "abc\\nmix compile failed\\n"
      iex> Conductor.Runtime.Deploy.Decision.failed_text("abc", "0123456789", 4)
      "abc\\n0123 ... (cut at 4 characters; the build log of the copy holds all of it)\\n"
  """
  @spec failed_text(String.t(), String.t(), pos_integer()) :: String.t()
  def failed_text(commit, error, max) do
    error = String.trim(error)

    error =
      if String.length(error) > max,
        do:
          String.slice(error, 0, max) <>
            " ... (cut at #{max} characters; the build log of the copy holds all of it)",
        else: error

    "#{commit}\n#{error}\n"
  end

  @doc """
  The steps of the Deploy of `commit`, in order: the `checkout` steps with the commit in place of `:commit`, the
  `build` steps, then the `migrate` command (conductor#188).

      iex> Conductor.Runtime.Deploy.Decision.steps("abc", [["git", "checkout", :commit]], [["mix", "release"]], ["bin/c", "eval", "m()"])
      [["git", "checkout", "abc"], ["mix", "release"], ["bin/c", "eval", "m()"]]
  """
  @spec steps(String.t(), [[String.t() | :commit]], [[String.t()]], [String.t()]) :: [
          [String.t()]
        ]
  def steps(commit, checkout, build, migrate) do
    checkout =
      Enum.map(checkout, fn step -> Enum.map(step, &if(&1 == :commit, do: commit, else: &1)) end)

    checkout ++ build ++ [migrate]
  end
end
