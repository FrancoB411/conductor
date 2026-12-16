defmodule Conductor.PartitionCoverageGateTest do
  # conductor#407, the rule of conductor#368 and conductor#385: the changed-line coverage gate reads the report that
  # `mix test.partitions --cover` merges, as it read the report of one BEAM. Two partitions export real coverage, the
  # merge of the task joins them, and the gate line of the CI step "Changed lines are covered" reads the result
  # (Conductor.PartitionCoverage). It needs diff-cover on the PATH: tagged diff_cover, so `mix test` leaves it out, and
  # the CI step runs it with the diff-cover that it installs.
  use ExUnit.Case, async: true

  import Conductor.PartitionCoverage, only: [line: 1]

  alias Conductor.PartitionCoverage

  @moduletag :diff_cover
  @moduletag :tmp_dir

  # Partition 1 runs today/1, partition 2 runs start_of_day/1, and no partition runs clock/1 (PartitionCoverage.line/1
  # finds each line). The exports and the merges run once for the module, in a folder of its own.
  setup_all do
    tmp =
      Path.join(
        System.tmp_dir!(),
        "partition-coverage-gate-#{System.unique_integer([:positive])}"
      )

    on_exit(fn -> File.rm_rf!(tmp) end)
    both = Path.join(tmp, "both")
    PartitionCoverage.export!(both, 1)
    PartitionCoverage.export!(both, 2)
    one = Path.join(tmp, "one")
    File.mkdir_p!(one)
    File.cp!(Path.join(both, "1.coverdata"), Path.join(one, "1.coverdata"))

    {:ok,
     dir: tmp,
     merged: PartitionCoverage.merge!(both, Path.join(tmp, "merged")),
     partition_1: PartitionCoverage.merge!(one, Path.join(tmp, "partition-1"))}
  end

  # diff-cover splits its --format value at each comma, and the tmp_dir of a test holds the name of the test.
  setup %{dir: dir},
    do:
      {:ok, html: Path.join(dir, "diff-cover-report-#{System.unique_integer([:positive])}.html")}

  test "the gate passes on the merged report when each changed line ran in some partition", %{
    tmp_dir: tmp,
    merged: merged,
    html: html
  } do
    diff =
      PartitionCoverage.diff!(Path.join(tmp, "change.diff"), [line(:today), line(:start_of_day)])

    {out, code} = PartitionCoverage.gate(merged, diff, html)

    assert code == 0, out
    assert out =~ "#{PartitionCoverage.file()} (100%)"
    assert File.exists?(html)
  end

  test "the gate fails on the report of one partition alone, and names the line that the other partition ran",
       %{
         tmp_dir: tmp,
         partition_1: partition_1,
         html: html
       } do
    diff =
      PartitionCoverage.diff!(Path.join(tmp, "change.diff"), [line(:today), line(:start_of_day)])

    {out, code} = PartitionCoverage.gate(partition_1, diff, html)

    assert code != 0, out

    assert out =~
             ~r/#{Regex.escape(PartitionCoverage.file())} \(50(\.0)?%\): Missing lines #{line(:start_of_day)}\b/
  end

  test "the gate fails on the merged report for a changed line that no partition ran", %{
    tmp_dir: tmp,
    merged: merged,
    html: html
  } do
    diff = PartitionCoverage.diff!(Path.join(tmp, "change.diff"), [line(:clock), line(:today)])
    {out, code} = PartitionCoverage.gate(merged, diff, html)

    assert code != 0, out
    assert out =~ ~r/Missing lines #{line(:clock)}\b/
  end
end
