defmodule Conductor.LawCases do
  @moduledoc """
  The case count of each law of `test/laws/` (conductor#613). The rule is in guides/architecture/capacity.md, "The
  Laws Run Fewer Cases on a Pull Request".

  Each `check all` of `test/laws/` sets `max_runs: LawCases.max_runs(full)`. `full` is the count that the law names.
  `test/architecture/law_case_count_test.exs` fails any other `max_runs`.

  The job `laws` of PR QA sets `LAW_CASES`. It sets `full` in the nightly run of master, and `pr` on a pull
  request and at a push to master.
  With `full`, StreamData runs the full count of each law. With a number, such as `LAW_CASES=50000`, StreamData runs
  that many cases of each law: a developer looks for a rare failing case so (conductor#703). With any other value, or
  none, StreamData runs at most 200 cases of each law. The workstation sets no value.
  """

  @pull_request 200

  @doc "The case count of a law that names `full` cases, for the `LAW_CASES` of this run."
  def max_runs(full), do: max_runs(full, System.get_env("LAW_CASES"))

  @doc """
  The case count of a law that names `full` cases, for the value `law_cases` of `LAW_CASES`. It is `full` for
  `"full"`, and the number for a positive number. It is at most #{@pull_request} for any other value or nil.

      iex> Conductor.LawCases.max_runs(2_000, "full")
      2000
      iex> Conductor.LawCases.max_runs(2_000, "pr")
      200
      iex> Conductor.LawCases.max_runs(2_000, "50000")
      50000
      iex> Conductor.LawCases.max_runs(2_000, "0")
      200
      iex> Conductor.LawCases.max_runs(100, nil)
      100
  """
  def max_runs(full, "full") when is_integer(full) and full > 0, do: full

  def max_runs(full, law_cases) when is_integer(full) and full > 0,
    do: number(law_cases) || min(full, @pull_request)

  @doc "The line that the job `laws` prints before the laws run: the case count of this run."
  def summary(law_cases \\ System.get_env("LAW_CASES")) do
    cond do
      law_cases == "full" ->
        "LAW_CASES=full: each law runs its full case count."

      number = number(law_cases) ->
        "LAW_CASES=#{law_cases}: each law runs #{number} cases."

      true ->
        "LAW_CASES=#{law_cases || "(unset)"}: each law runs at most #{@pull_request} cases."
    end
  end

  # The positive number that `law_cases` names, or nil.
  defp number(law_cases) do
    case Integer.parse(law_cases || "") do
      {number, ""} when number > 0 -> number
      _other -> nil
    end
  end
end
