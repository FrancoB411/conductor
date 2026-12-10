defmodule Conductor.E2eParts do
  @moduledoc """
  The two parts of the end-to-end tests (`mix test --only e2e`), which the job e2e of CI runs at the same time, one
  part in each run of its matrix (conductor#438, `mix test.e2e`).

  Part 1 runs the test files of `first/0`, the slowest e2e files. Part 2 runs every other test file of the suite. So
  each e2e test runs in exactly one part, and a new e2e test file goes to part 2 with no edit here. Each part runs
  `mix test --only e2e` on its files, so a test file with no e2e test runs nothing.

  The two parts take about the same time: move a file into or out of `first/0` when the times of the two runs of the
  job e2e drift apart. `mix test --only e2e --slowest-modules 40` gives the time of each file.
  """

  # The three slowest e2e test files. On 2026-12-10 `mix test --only e2e --slowest-modules 40` took 405 s on the
  # workstation: these three files took 204 s, and the other ten 200 s (conductor#438).
  @first [
    "test/features/conductor_364_test.exs",
    "test/features/conductor_46_test.exs",
    "test/features/conductor_383_test.exs"
  ]

  @doc "The part numbers, in the order of the matrix of the job e2e."
  def numbers, do: [1, 2]

  @doc "The test files of part 1: the three slowest e2e test files."
  def first, do: @first

  @doc """
  Every test file that `mix test` loads: each `*_test.exs` under `test/`, in the order of the file names.
  """
  def all_test_files, do: Enum.sort(Path.wildcard("test/**/*_test.exs"))

  @doc "The test files of the part `number`."
  def files(1), do: @first
  def files(2), do: all_test_files() -- @first

  @doc "The arguments of `mix test` for the part `number`."
  def args(number), do: ["--only", "e2e" | files(number)]
end
