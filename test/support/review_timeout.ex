defmodule Conductor.Test.ReviewTimeout do
  @moduledoc """
  The time limits of the review timeout test (test/conductor/adapters/reviewer/claude_code_test.exs, conductor#445), so
  the test and the scenario of conductor#445 that proves its margin read the same numbers.

  The stand-in for `claude` is an Elixir script: its VM must start and ignore TERM before `timeout` sends TERM. On a
  loaded CI runner the VM took more than 2 s to start, so the limit leaves it 5 s. The grace time is short, so the test
  ends soon after KILL, and long enough that a call that TERM ended (at about `timeout_secs`) and a call that KILL ended
  (at `timeout_secs` + `kill_after_secs`) are far apart.
  """

  @timeout_secs 5
  @kill_after_secs 3

  @doc "The settings of the Reviewer for the review timeout test."
  @spec settings() :: keyword()
  def settings, do: [timeout_secs: @timeout_secs, kill_after_secs: @kill_after_secs]

  @doc """
  The least time, in microseconds, that a call takes when KILL ended it: the limit plus half of the grace time. A call
  that TERM ended takes less.
  """
  @spec killed_after_micros() :: pos_integer()
  def killed_after_micros, do: (@timeout_secs * 1_000 + div(@kill_after_secs * 1_000, 2)) * 1_000
end
