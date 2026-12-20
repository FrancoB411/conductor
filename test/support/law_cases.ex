defmodule Conductor.LawCases do
  @moduledoc """
  The case count of each law of `test/laws/` (conductor#613; guides/architecture/capacity.md, "The Laws Run Fewer
  Cases on a Pull Request"). Each `check all` there sets `max_runs: LawCases.max_runs(full)`, with `full` the count
  that the law names (`test/architecture/law_case_count_test.exs`).

  The job `laws` of PR QA sets `LAW_CASES`: `full` in the nightly run of master, and `pr` on a pull request. With
  `full`, StreamData runs the full count of each law. With any other value, or none, as on the workstation, it runs at
  most 200 cases of each law. So a pull request ends fast, and the nightly run still finds a rare case that breaks a
  law.
  """

  @pull_request 200

  @doc "The case count of a law that names `full` cases, for the `LAW_CASES` of this run."
  def max_runs(full), do: max_runs(full, System.get_env("LAW_CASES"))

  @doc """
  The case count of a law that names `full` cases, for the value `law_cases` of `LAW_CASES`: `full` for `"full"`, and
  at most #{@pull_request} for any other value or nil.

      iex> Conductor.LawCases.max_runs(2_000, "full")
      2000
      iex> Conductor.LawCases.max_runs(2_000, "pr")
      200
      iex> Conductor.LawCases.max_runs(100, nil)
      100
  """
  def max_runs(full, "full") when is_integer(full) and full > 0, do: full
  def max_runs(full, _law_cases) when is_integer(full) and full > 0, do: min(full, @pull_request)

  @doc "The line that the job `laws` prints before the laws run: the case count of this run."
  def summary(law_cases \\ System.get_env("LAW_CASES")) do
    case law_cases do
      "full" -> "LAW_CASES=full: each law runs its full case count."
      other -> "LAW_CASES=#{other || "(unset)"}: each law runs at most #{@pull_request} cases."
    end
  end
end
