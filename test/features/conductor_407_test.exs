defmodule Conductor.Features.Conductor407Test do
  # dendral/conductor#407: CI and `mix precommit` run the test suite in partitions at the same time
  # (Conductor.TestPartitions, `mix test.partitions`). A full suite inside a test of that suite would write to the
  # SQLite files of the partitions that run it, so the scenarios run the runner with a small script in place of
  # `mix test`.
  # The coverage scenario exports and merges real coverdata in child `mix run`s (Conductor.PartitionCoverage): a :cover
  # call in this VM would stop the coverage of the run itself.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-407.feature"

  import ExUnit.CaptureIO

  alias Conductor.PartitionCoverage
  alias Conductor.TestPartitions

  @moduletag :tmp_dir

  # Scenario: Each partition has its own database

  defgiven ~r/^the suite split into N partitions\z/, _, %{tmp_dir: tmp} do
    {:ok, %{count: 3, command: partition_script(tmp, 0, true)}}
  end

  defwhen ~r/^the partitions run at the same time\z/, _, %{count: count, command: command} do
    failed = run_quietly(count, command)
    {:ok, %{failed: failed}}
  end

  defthen ~r/^each one writes to its own SQLite file, and every test passes\z/, _, %{
    tmp_dir: tmp,
    count: count,
    failed: failed
  } do
    runs =
      for n <- 1..count, do: tmp |> Path.join("partition-#{n}") |> File.read!() |> String.split()

    databases = for [_start, _stop, database] <- runs, do: database
    assert length(Enum.uniq(databases)) == count
    assert Enum.all?(databases, &String.ends_with?(&1, ".db"))

    # At the same time: every partition starts before any partition stops.
    {starts, stops} = runs |> Enum.map(fn [start, stop, _] -> {start, stop} end) |> Enum.unzip()

    assert Enum.max(Enum.map(starts, &String.to_integer/1)) <
             Enum.min(Enum.map(stops, &String.to_integer/1))

    assert failed == []
  end

  # Scenario: Coverage covers every partition

  # Partition 1 calls Conductor.Core.OwnerTime.today/1, partition 2 calls start_of_day/1 (PartitionCoverage.line/1).
  defgiven ~r/^the partitions have run\z/, _, %{tmp_dir: tmp} do
    coverdata = Path.join(tmp, "cover")
    PartitionCoverage.export!(coverdata, 1)
    PartitionCoverage.export!(coverdata, 2)
    {:ok, %{coverdata: coverdata}}
  end

  defwhen ~r/^CI builds the coverage report\z/, _, %{tmp_dir: tmp, coverdata: coverdata} do
    report = PartitionCoverage.merge!(coverdata, Path.join(tmp, "report"))
    {:ok, %{report: File.read!(report)}}
  end

  defthen ~r/^the report holds the lines of all partitions, and the changed-line check reads it as before\z/,
          _,
          %{report: report} do
    # diff-cover finds the file of each class from a <source> folder and the class filename, as in the report of one
    # VM: the lib/ folder of this repo, and the path in it.
    assert report =~ "<source>#{Path.expand("../../lib", __DIR__)}</source>"

    [class] =
      Regex.run(~r/<class [^>]*filename="conductor\/core\/owner_time.ex".*?<\/class>/s, report)

    assert hits(class, PartitionCoverage.line(:today)) > 0
    assert hits(class, PartitionCoverage.line(:start_of_day)) > 0
    assert hits(class, PartitionCoverage.line(:clock)) == 0

    # test/conductor/partition_coverage_gate_test.exs runs the gate line of CI on this report.
  end

  # Scenario: The suite is faster

  # The script stands for a suite of 4 parts of 0.5 s each: a partition of N runs 4 / N of them.
  defgiven ~r/^the same commit\z/, _, %{tmp_dir: tmp} do
    {:ok, %{command: partition_script(tmp, 2, false)}}
  end

  defwhen ~r/^CI runs the test job with partitions and without\z/, _, %{command: command} do
    {:ok, %{one: timed_output(1, command), four: timed_output(4, command)}}
  end

  defthen ~r/^the PR gives both wall times, and the partitioned run is faster\z/, _, %{
    one: one,
    four: four
  } do
    assert wall_time(four) < wall_time(one)
  end

  # A stand-in for `mix test --partitions N`: it writes its start time, its stop time and, with `database?`, the
  # database file that config/test.exs gives its MIX_TEST_PARTITION. It sleeps `suite / N` seconds between them.
  defp partition_script(tmp, suite, database?) do
    script = Path.join(tmp, "partition.sh")
    config = Path.expand("../../config/test.exs", __DIR__)

    File.write!(script, """
    #!/bin/sh
    start=$(date +%s%N)
    sleep $(awk "BEGIN { print #{suite} / $3 }") 0.3
    database=none
    #{if database?, do: ~s|database=$(elixir -e 'IO.puts(Config.Reader.read!("#{config}", env: :test)[:conductor][Conductor.Runtime.Storage.Repo][:database])')|}
    echo "$start $(date +%s%N) $database" > "#{tmp}/partition-$MIX_TEST_PARTITION"
    """)

    File.chmod!(script, 0o755)
    script
  end

  defp run_quietly(count, command) do
    {failed, _output} =
      with_io(fn -> TestPartitions.run(count, "test", [], command: command) end)

    failed
  end

  defp timed_output(count, command) do
    capture_io(fn -> TestPartitions.run(count, "test", [], command: command) end)
  end

  defp wall_time(output) do
    [_, seconds] = Regex.run(~r/partitions ran at the same time in ([\d.]+) s/, output)
    String.to_float(seconds)
  end

  defp hits(class, line) do
    [_, hits] = Regex.run(~r/<line number="#{line}" hits="(\d+)"/, class)
    String.to_integer(hits)
  end
end
