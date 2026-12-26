defmodule Conductor.E2eParts do
  @moduledoc """
  The two parts of the end-to-end tests (`mix test --only e2e`), which the jobs e2e-1 and e2e-2 of CI run at the same
  time (conductor#438, `mix test.e2e`).

  `split/3` picks the parts from the measured time of each test file (conductor#771): the longest file first, each to
  the part with less time. So nobody edits a list of files. The files of one group of `groups/0` stay in one part.

  Each e2e test file has its time in `seconds/0`, and `check/2` names each file that has none
  (`test/features/conductor_613_test.exs`). A file with no time still runs: it counts as 0 seconds, so it goes to the
  part with less time.

  When a Card adds an e2e test file, or a file gets slower or faster, copy the new time from the log of its CI job into
  `seconds/0`. `mix test.e2e` prints the time of each file.
  """

  alias Conductor.StoryPictures

  # The time of each e2e test file, in seconds: 599 s together. `mix test.e2e` measured them on the workstation on
  # 2026-12-26, with 2 Playwright workers, as the jobs e2e-1 and e2e-2 use. The first file that asks for a shared result
  # makes it, so its time holds that work (`Conductor.OncePerRun`, conductor#774).
  @seconds %{
    "test/features/conductor_656_test.exs" => 76,
    "test/conductor_web/storybook_visual_test.exs" => 52,
    "test/features/conductor_721_test.exs" => 47,
    "test/features/conductor_46_test.exs" => 45,
    "test/features/conductor_387_test.exs" => 40,
    "test/features/conductor_182_test.exs" => 34,
    "test/features/conductor_364_test.exs" => 34,
    "test/features/conductor_569_test.exs" => 28,
    "test/features/conductor_661_test.exs" => 26,
    "test/features/conductor_375_test.exs" => 25,
    "test/features/conductor_383_test.exs" => 25,
    "test/features/conductor_645_test.exs" => 24,
    "test/features/conductor_774_test.exs" => 22,
    "test/features/conductor_363_test.exs" => 13,
    "test/features/conductor_698_test.exs" => 13,
    "test/features/conductor_465_test.exs" => 12,
    "test/features/conductor_582_test.exs" => 12,
    "test/features/conductor_406_test.exs" => 10,
    "test/features/conductor_662_test.exs" => 10,
    "test/features/conductor_248_test.exs" => 7,
    "test/conductor_web/status_pill_e2e_test.exs" => 6,
    "test/features/conductor_708_test.exs" => 6,
    "test/features/conductor_370_test.exs" => 5,
    "test/features/conductor_715_test.exs" => 5,
    "test/conductor_web/start_visual_test.exs" => 4,
    "test/features/conductor_203_test.exs" => 4,
    "test/features/conductor_497_test.exs" => 4,
    "test/features/conductor_697_test.exs" => 4,
    "test/features/conductor_716_test.exs" => 3,
    "test/features/conductor_427_test.exs" => 2,
    "test/features/conductor_485_test.exs" => 1
  }

  # A tag of a test, or of a scenario in a feature file.
  @test_tag ~r/^\s*@(?:module|describe)?tag\b.*\be2e\b/m
  @scenario_tag ~r/^\s*@(?:.*\s@)?e2e\b/m

  @typedoc "A test file, by its path from the repo root."
  @type file :: String.t()

  @doc "The part numbers: the job e2e-N of CI runs the part N."
  @spec numbers() :: [pos_integer()]
  def numbers, do: [1, 2]

  @doc "The measured time of each e2e test file, in seconds."
  @spec seconds() :: %{file() => non_neg_integer()}
  def seconds, do: @seconds

  @doc """
  The groups of files that stay in one part: the test files of the Storybook pictures, so one job runs the pictures once
  (conductor#774).
  """
  @spec groups() :: [[file()]]
  def groups, do: [StoryPictures.test_files()]

  @doc "Every test file that `mix test` loads: each `*_test.exs` under `test/`, in the order of the file names."
  @spec all_test_files() :: [file()]
  def all_test_files, do: Enum.sort(Path.wildcard("test/**/*_test.exs"))

  @doc """
  Every test file that holds an e2e test, in the order of the file names: a tag of the file, or of a scenario of its
  feature file, names `e2e`.
  """
  @spec files() :: [file()]
  def files, do: Enum.filter(all_test_files(), &e2e?/1)

  @doc "The e2e test files of the part `number`."
  @spec files(pos_integer()) :: [file()]
  def files(number), do: Enum.at(split(files(), @seconds, groups()), number - 1)

  @doc """
  Splits `files` into the two parts by their time in `seconds`: the longest file or group first, each to the part with
  less time. The parts differ by at most the time of the longest file or group. The same times give the same parts.
  """
  @spec split([file()], %{file() => non_neg_integer()}, [[file()]]) :: [[file()]]
  def split(files, seconds, groups \\ []) do
    (groups(files, groups) ++ Enum.map(files -- Enum.concat(groups), &[&1]))
    |> Enum.sort_by(&{-time(&1, seconds), &1})
    |> Enum.reduce([[], []], fn item, [one, two] ->
      if time(one, seconds) <= time(two, seconds),
        do: [one ++ item, two],
        else: [one, two ++ item]
    end)
  end

  # The files of each group that are in `files`, without an empty group.
  defp groups(files, groups) do
    for group <- groups, held = Enum.filter(group, &(&1 in files)), held != [], do: held
  end

  @doc "The time of `files` together, in seconds. A file with no measured time counts as 0."
  @spec time([file()], %{file() => non_neg_integer()}) :: non_neg_integer()
  def time(files, seconds), do: files |> Enum.map(&Map.get(seconds, &1, 0)) |> Enum.sum()

  @doc """
  `:ok`, or `{:error, message}` that names each file of `files` with no time in `seconds` and the command that measures
  it, and each file of `seconds` that is no e2e test file.
  """
  @spec check([file()], %{file() => non_neg_integer()}) :: :ok | {:error, String.t()}
  def check(files, seconds) do
    missing =
      for file <- files,
          not is_map_key(seconds, file),
          do:
            "#{file} has no measured time. Measure it: " <>
              "PLAYWRIGHT_WORKERS=2 mix test --only e2e --slowest-modules 1 #{file}"

    gone =
      for file <- Enum.sort(Map.keys(seconds)),
          file not in files,
          do: "#{file} has a measured time, but holds no e2e test. Remove its line"

    case missing ++ gone do
      [] -> :ok
      lines -> {:error, Enum.join(lines ++ ["The times are in test/support/e2e_parts.ex"], "\n")}
    end
  end

  @doc """
  The arguments of `mix test` for the part `number`. `--slowest-modules` prints the time of each test file of the part
  in the log of its CI job (conductor#613), for `seconds/0`.
  """
  @spec args(pos_integer()) :: [String.t()]
  def args(number), do: ["--only", "e2e", "--slowest-modules", "40" | files(number)]

  @doc "Whether the test file `file` holds an e2e test."
  @spec e2e?(file()) :: boolean()
  def e2e?(file) do
    text = File.read!(file)
    text =~ @test_tag or Enum.any?(features(text), &(File.read!(&1) =~ @scenario_tag))
  end

  # The feature file that a Cabbage test runs: `use Cabbage.Feature, ..., file: "<name>.feature"`.
  defp features(text) do
    for [_match, name] <- Regex.scan(~r/\bfile: "([^"]+\.feature)"/, text),
        path = Path.join("test/features", name),
        File.regular?(path),
        do: path
  end
end
