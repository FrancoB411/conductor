defmodule Conductor.E2eParts do
  @moduledoc """
  The two parts of the end-to-end tests (`mix test --only e2e`), which the jobs e2e-1 and e2e-2 of CI run at the same
  time (conductor#438, `mix test.e2e`).

  Part 1 runs the test files of `first/0`. Part 2 runs every other test file of the suite. So each e2e test runs in
  exactly one part, and a new e2e test file goes to part 2 with no edit here. Each part runs `mix test --only e2e` on
  its files, so a test file with no e2e test runs nothing.

  By the times of `seconds/0`, the two parts differ by less than 1 minute (`test/features/conductor_613_test.exs`).
  When the times of the jobs e2e-1 and e2e-2 drift apart, split the parts again:

  1. Copy the time of each file from the log of each job into `seconds/0`. `mix test.e2e` prints the times.
  2. Move a file into or out of `first/0`. Keep the files of the Storybook pictures in one part (conductor#774).
  """

  # The time of each e2e test file, in seconds (conductor#613). `mix test.e2e` measured them on the workstation on
  # 2026-12-26, with 2 Playwright workers, as the jobs e2e-1 and e2e-2 use. All files took 615 s. The first file that
  # asks for a shared result makes it, so its time holds that work (`Conductor.OncePerRun`, conductor#774).
  @seconds %{
    "test/features/conductor_656_test.exs" => 107,
    "test/features/conductor_46_test.exs" => 46,
    "test/conductor_web/storybook_visual_test.exs" => 44,
    "test/features/conductor_387_test.exs" => 38,
    "test/features/conductor_721_test.exs" => 37,
    "test/features/conductor_698_test.exs" => 33,
    "test/features/conductor_364_test.exs" => 32,
    "test/features/conductor_774_test.exs" => 32,
    "test/features/conductor_383_test.exs" => 31,
    "test/features/conductor_569_test.exs" => 28,
    "test/features/conductor_661_test.exs" => 23,
    "test/features/conductor_375_test.exs" => 21,
    "test/features/conductor_182_test.exs" => 19,
    "test/features/conductor_645_test.exs" => 16,
    "test/features/conductor_363_test.exs" => 16,
    "test/features/conductor_406_test.exs" => 12,
    "test/features/conductor_582_test.exs" => 11,
    "test/features/conductor_465_test.exs" => 9,
    "test/features/conductor_708_test.exs" => 9,
    "test/features/conductor_248_test.exs" => 8,
    "test/features/conductor_370_test.exs" => 7,
    "test/features/conductor_203_test.exs" => 6,
    "test/features/conductor_662_test.exs" => 6,
    "test/features/conductor_497_test.exs" => 5,
    "test/features/conductor_716_test.exs" => 5,
    "test/conductor_web/status_pill_e2e_test.exs" => 4,
    "test/features/conductor_697_test.exs" => 3,
    "test/conductor_web/start_visual_test.exs" => 3,
    "test/features/conductor_715_test.exs" => 2,
    "test/features/conductor_427_test.exs" => 1,
    "test/features/conductor_485_test.exs" => 1
  }

  # The files of part 1, by their time above. Part 1 takes 320 s, and part 2 takes 295 s. Part 2 also loads each
  # test file with no e2e test, which takes about 25 s more. The three files that ask for the Storybook pictures stand
  # together, so one job runs the pictures once (Conductor.StoryPictures, conductor#774).
  @first [
    "test/features/conductor_656_test.exs",
    "test/features/conductor_46_test.exs",
    "test/conductor_web/storybook_visual_test.exs",
    "test/features/conductor_364_test.exs",
    "test/features/conductor_383_test.exs",
    "test/features/conductor_661_test.exs",
    "test/features/conductor_182_test.exs",
    "test/features/conductor_370_test.exs",
    "test/features/conductor_203_test.exs",
    "test/features/conductor_497_test.exs"
  ]

  @doc "The part numbers: the job e2e-N of CI runs the part N."
  def numbers, do: [1, 2]

  @doc "The test files of part 1, chosen by their measured time."
  def first, do: @first

  @doc "The measured time of each e2e test file, in seconds."
  def seconds, do: @seconds

  @doc """
  Every test file that `mix test` loads: each `*_test.exs` under `test/`, in the order of the file names.
  """
  def all_test_files, do: Enum.sort(Path.wildcard("test/**/*_test.exs"))

  @doc "The test files of the part `number`."
  def files(1), do: @first
  def files(2), do: all_test_files() -- @first

  @doc """
  The arguments of `mix test` for the part `number`. `--slowest-modules` prints the time of each test file of the part
  in the log of its CI job (conductor#613). So a reader can split the parts again by time.
  """
  def args(number), do: ["--only", "e2e", "--slowest-modules", "40" | files(number)]
end
