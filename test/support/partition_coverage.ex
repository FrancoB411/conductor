defmodule Conductor.PartitionCoverage do
  @moduledoc """
  Real coverage of two partitions, for the checks of `mix test.partitions --cover` (conductor#407): each partition
  runs one function of `Conductor.Core.BurnDown` under `:cover` and exports it, and `merge!/2` merges the exports with
  `Conductor.TestPartitions.merge_coverage/2`, the merge of the task. Each step runs in a child `mix run`: a `:cover`
  call in the test BEAM would stop the coverage of the run itself.

  Partition 1 runs `due?/2`, partition 2 runs `oldest_kept/1`, and no partition runs `row/2`. `line/1` finds the line
  that each one runs in the file, so an edit of `Conductor.Core.BurnDown` breaks no check here.
  """

  import ExUnit.Assertions

  alias Conductor.PrQa

  @file_path "lib/conductor/core/burn_down.ex"
  @calls %{
    1 => "BurnDown.due?(nil, DateTime.utc_now())",
    2 => "BurnDown.oldest_kept(~D[2026-12-09])"
  }

  # The first line of each function's body that `:cover` counts: the `do:` line at or after its `def`.
  @defs %{due?: "def due?(", oldest_kept: "def oldest_kept(", row: "def row("}

  @doc "The file of the module that the partitions run, from the root of the repo."
  def file, do: @file_path

  @doc """
  The number of the line of `file/0` that `function` runs, `:due?` (partition 1), `:oldest_kept` (partition 2) or
  `:row` (no partition): the first line with `do:` at or after the `def` of the function.
  """
  def line(function) do
    lines = @file_path |> File.read!() |> String.split("\n") |> Enum.with_index(1)
    def = Map.fetch!(@defs, function)

    {_text, start} =
      Enum.find(lines, &String.contains?(elem(&1, 0), def)) ||
        flunk("#{@file_path} has no #{def}")

    {_text, n} =
      Enum.find(lines, fn {text, n} -> n >= start and String.contains?(text, "do:") end) ||
        flunk("#{@file_path} has no do: after #{def}")

    n
  end

  @doc "Writes the coverage of `partition` (1 or 2) to `<dir>/<partition>.coverdata`, as `mix test --partitions` does."
  def export!(dir, partition) do
    File.mkdir_p!(dir)
    path = Path.join(dir, "#{partition}.coverdata")

    mix_run!("""
    alias Conductor.Core.BurnDown
    {:ok, _} = :cover.start()
    {:ok, _} = :cover.compile_beam(BurnDown)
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
  Runs the diff-cover line of the CI step "Changed lines are covered" on `report` in the root of this repo. A diff
  file stands in for the base of the step, since a test never commits in the workspace repo, and the HTML report goes
  to `html`. Returns `{output, exit code}`.
  """
  def gate(report, diff_file, html) do
    line =
      "suite"
      |> PrQa.step!("Changed lines are covered")
      |> String.split("\n")
      |> Enum.find(&String.starts_with?(&1, "diff-cover "))

    assert line, "the step \"Changed lines are covered\" has no diff-cover line"

    command =
      line
      |> String.replace("diff-cover cover/cobertura.xml ", "diff-cover #{report} ")
      |> String.replace(~r/--compare-branch=("[^"]*"|\S+)/, "--diff-file=#{diff_file}")
      |> String.replace("html:diff-cover-report.html", "html:#{html}")

    assert command =~ report and command =~ diff_file and command =~ html, command
    System.cmd("sh", ["-e", "-c", command], stderr_to_stdout: true)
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
