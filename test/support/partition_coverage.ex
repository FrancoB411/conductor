defmodule Conductor.PartitionCoverage do
  @moduledoc """
  Real coverage of two partitions, for the checks of `mix test.partitions --cover` (conductor#407): each partition
  runs one function of `Conductor.Core.OwnerTime` under `:cover` and exports it, and `merge!/2` merges the exports with
  `Conductor.TestPartitions.merge_coverage/2`, the merge of the task. Each step runs in a child `mix run`: a `:cover`
  call in the test BEAM would stop the coverage of the run itself.

  Partition 1 runs `today/1`, partition 2 runs `start_of_day/1`, and no partition runs `clock/1`. `line/1` finds the
  line that each one runs in the file, so an edit of `Conductor.Core.OwnerTime` breaks no check here.
  """

  import ExUnit.Assertions

  alias Conductor.PrQa

  @file_path "lib/conductor/core/owner_time.ex"
  @calls %{
    1 => "OwnerTime.today(DateTime.utc_now())",
    2 => "OwnerTime.start_of_day(~D[2026-12-09])"
  }

  # The line of each function that `:cover` counts: the first line at or after its `def` that holds the marker. A
  # one-line function counts its `do:` line; `clock/1` counts the last call of its pipe.
  @defs %{
    today: {"def today(", "do:"},
    start_of_day: {"def start_of_day(", "do:"},
    clock: {"def clock(", "Calendar.strftime("}
  }

  @doc "The file of the module that the partitions run, from the root of the repo."
  def file, do: @file_path

  @doc """
  The number of the line of `file/0` that `function` runs, `:today` (partition 1), `:start_of_day` (partition 2) or
  `:clock` (no partition): the first line with its marker at or after the `def` of the function.
  """
  def line(function) do
    lines = @file_path |> File.read!() |> String.split("\n") |> Enum.with_index(1)
    {def, marker} = Map.fetch!(@defs, function)

    {_text, start} =
      Enum.find(lines, &String.contains?(elem(&1, 0), def)) ||
        flunk("#{@file_path} has no #{def}")

    {_text, n} =
      Enum.find(lines, fn {text, n} -> n >= start and String.contains?(text, marker) end) ||
        flunk("#{@file_path} has no #{marker} after #{def}")

    n
  end

  @doc "Writes the coverage of `partition` (1 or 2) to `<dir>/<partition>.coverdata`, as `mix test --partitions` does."
  def export!(dir, partition) do
    File.mkdir_p!(dir)
    path = Path.join(dir, "#{partition}.coverdata")

    mix_run!("""
    alias Conductor.Core.OwnerTime
    {:ok, _} = :cover.start()
    {:ok, _} = :cover.compile_beam(OwnerTime)
    #{Map.fetch!(@calls, partition)}
    :ok = :cover.export(#{inspect(String.to_charlist(path))})
    """)
  end

  @doc "Merges the coverdata files of `dir` into `<output>/cobertura.xml`, and returns its path."
  def merge!(dir, output) do
    mix_run!("Conductor.TestPartitions.merge_coverage(#{inspect(dir)}, #{inspect(output)})")
    Path.join(output, "cobertura.xml")
  end

  @doc """
  Writes a diff to `path` that adds `lines` of `file/0`, with their text, as `git diff` prints it, and returns `path`.
  """
  def diff!(path, lines) do
    text = File.read!(@file_path) |> String.split("\n") |> List.to_tuple()

    hunks =
      for line <- lines, into: "" do
        "@@ -#{line - 1},0 +#{line},1 @@\n+#{elem(text, line - 1)}\n"
      end

    File.write!(path, """
    diff --git a/#{@file_path} b/#{@file_path}
    --- a/#{@file_path}
    +++ b/#{@file_path}
    #{hunks}\
    """)

    path
  end

  @doc """
  Runs the gate line of the CI step "Changed lines are covered" on `report` in the root of this repo. A diff file
  stands in for the base of the step, since a test never commits in the workspace repo, and the HTML report goes to
  `html`. Returns `{output, exit code}`.
  """
  def gate(report, diff_file, html) do
    command =
      "<base>"
      |> PrQa.ci_gate()
      |> String.replace(~s(--compare-branch="<base>"), "--diff-file=#{diff_file}")

    assert command =~ diff_file, command
    PrQa.run_gate(command, env: [{"DIFF_COVER_REPORT", report}, {"DIFF_COVER_HTML", html}])
  end

  defp mix_run!(script) do
    {out, status} =
      System.cmd("mix", ["run", "--no-start", "--no-compile", "--no-deps-check", "-e", script],
        env: [{"MIX_ENV", "test"}],
        stderr_to_stdout: true
      )

    assert status == 0, out
    out
  end
end
