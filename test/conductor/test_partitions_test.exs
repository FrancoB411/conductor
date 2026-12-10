defmodule Conductor.TestPartitionsTest do
  # conductor#407: the runner of `mix test.partitions`, with a small script in place of `mix`, and the two callers that
  # run it: the job suite of CI and `mix precommit`.
  use ExUnit.Case, async: true

  import ExUnit.CaptureIO

  alias Conductor.PrQa
  alias Conductor.TestPartitions

  @moduletag :tmp_dir

  # A stand-in for `mix`: it writes its arguments to a file named by its MIX_TEST_PARTITION ("none" with no partition),
  # prints `output`, and exits 1 for the partition `failing`.
  defp script(tmp, failing, output \\ "1 test, 0 failures") do
    path = Path.join(tmp, "mix.sh")

    File.write!(path, """
    #!/bin/sh
    echo "$@" > "#{tmp}/run-${MIX_TEST_PARTITION:-none}"
    printf '%s\\n' '#{output}'
    [ "${MIX_TEST_PARTITION:-none}" = "#{failing}" ] && exit 1
    exit 0
    """)

    File.chmod!(path, 0o755)
    path
  end

  defp run(count, command, opts \\ []) do
    with_io(fn ->
      TestPartitions.run(count, "test", ["--seed", "0"], [command: command] ++ opts)
    end)
  end

  test "each partition runs mix test with its number and the count", %{tmp_dir: tmp} do
    {[], _output} = run(2, script(tmp, "x"))

    assert File.read!(Path.join(tmp, "run-1")) == "test --partitions 2 --seed 0\n"
    assert File.read!(Path.join(tmp, "run-2")) == "test --partitions 2 --seed 0\n"
    refute File.exists?(Path.join(tmp, "run-none"))
  end

  test "a failed partition is named, and its output shows", %{tmp_dir: tmp} do
    {failed, output} = run(3, script(tmp, "2", "1 test, 1 failure"))

    assert failed == [2]
    assert output =~ "==== Partition 2 of 3: exit 1,"
    assert output =~ "1 test, 1 failure"
  end

  test "the whole-suite check runs with no partition, and is named when it fails", %{tmp_dir: tmp} do
    {failed, _output} = run(2, script(tmp, "none"), whole_suite_check: true)

    assert failed == ["the whole-suite check"]

    assert File.read!(Path.join(tmp, "run-none")) ==
             Enum.join(TestPartitions.whole_suite_args(), " ") <> "\n"
  end

  test "the coverage table of a partition is cut from its output", %{tmp_dir: tmp} do
    table = "1 test, 0 failures\n----------------\nCOV    FILE    LINES\n100.0% lib/a.ex    3"
    {[], output} = run(1, script(tmp, "x", table))

    assert output =~ "1 test, 0 failures"
    refute output =~ "COV    FILE"
  end

  # CI and `mix precommit` name no count, so both run the one count of TestPartitions.count/0.
  test "the job suite of CI runs the partitions of the one count, with coverage" do
    assert PrQa.step!("suite", "Test suite in partitions") == "mix test.partitions --cover"
    assert TestPartitions.count() == 4
  end

  test "mix precommit runs the partitions of the one count, not the suite in one BEAM" do
    precommit = Mix.Project.config()[:aliases][:precommit]
    assert Enum.filter(precommit, &String.starts_with?(&1, "test")) == ["test.partitions --cover"]
  end
end
