defmodule Conductor.Test.ReviewTimeout do
  @moduledoc """
  The time limit of the review timeout test (test/conductor/adapters/reviewer/claude_code_test.exs, conductor#445), so
  the test and the scenario of conductor#445 that proves its margin read the same numbers.

  The stand-in for `claude` is an Elixir script: its VM must start and ignore TERM before `timeout` sends TERM. On a
  loaded CI runner the VM took more than 2 s to start, so the limit leaves it 5 s. The Reviewer sends KILL 10 s after
  the limit (`--kill-after=10` in lib/conductor/adapters/reviewer/claude_code.ex), so a call that TERM ended (at about
  5 s) and a call that KILL ended (at about 15 s) are far apart.
  """

  @timeout_secs 5
  # The grace time of the Reviewer: `--kill-after=10`.
  @grace_secs 10

  @doc "The settings of the Reviewer for the review timeout test."
  @spec settings() :: keyword()
  def settings, do: [timeout_secs: @timeout_secs]

  @doc """
  The least time, in microseconds, that a call takes when KILL ended it: the limit plus half of the grace time. A call
  that TERM ended takes less.
  """
  @spec killed_after_micros() :: pos_integer()
  def killed_after_micros, do: (@timeout_secs + div(@grace_secs, 2)) * 1_000_000
end
