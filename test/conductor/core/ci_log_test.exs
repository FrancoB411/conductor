defmodule Conductor.Core.CILogTest do
  # dendral/conductor#341: the answer of the tool ci_log holds the lines that explain a red CI, and its JSON text stays
  # 40,000 characters or less, whatever the logs hold. test/features/conductor_341_test.exs reads a 4 MB log through
  # the tool; these tests hold the rules of the excerpt and of the bound.
  use ExUnit.Case, async: true

  alias Conductor.Core.CILog

  @stamp "2026-12-07T22:01:02.1234567Z "
  @bound 40_000

  test "a Card with no pull request has no CI result" do
    assert %{commit: nil, ci: nil, jobs: [], summary: summary} =
             CILog.answer("conductor#1", nil, nil, [])

    assert summary =~ "no pull request"
  end

  test "CI that runs still has not ended, and reads no log" do
    assert %{ci: "pending", jobs: [], summary: "CI has not ended on commit c0ffee1."} =
             CILog.answer("conductor#1", "c0ffee1", "pending", [%{name: "test", log: "x"}])
  end

  test "a red CI with no log that Conductor can read says so" do
    assert %{
             jobs: [],
             summary:
               "CI failed on commit c0ffee1. The failed jobs: none that Conductor can read."
           } =
             CILog.answer("conductor#1", "c0ffee1", "failure", [])
  end

  test "the excerpt drops the runner's times and the colour codes, and keeps a Mix error with its lines" do
    log = """
    #{@stamp}\e[33mwarning:\e[0m unused variable
    #{@stamp}** (Mix) mix format failed
    #{@stamp}    lib/a.ex
    #{@stamp}    lib/b.ex
    #{@stamp}make: *** [precommit] Error 1
    """

    assert %{
             result: [],
             failures: ["** (Mix) mix format failed\n    lib/a.ex\n    lib/b.ex"],
             left_out: 0,
             last_lines: last
           } = excerpt(log)

    assert last ==
             "warning: unused variable\n** (Mix) mix format failed\n    lib/a.ex\n    lib/b.ex\n" <>
               "make: *** [precommit] Error 1"
  end

  test "the excerpt keeps 20 failure blocks and counts the others" do
    log = Enum.map_join(1..25, "\n", &"  #{&1}) test number #{&1} (T)\n     test/t.exs:#{&1}\n")

    assert %{failures: failures, left_out: 5} = excerpt(log)
    assert length(failures) == 20
    assert hd(failures) == "  1) test number 1 (T)\n     test/t.exs:1"
  end

  test "the answer stays 40,000 characters or less with many jobs of long failure blocks and long lines" do
    long = String.duplicate("\"quoted\" \\ text ", 60)

    block = fn n ->
      ["  #{n}) test long #{n} (T)\n" | for(i <- 1..60, do: "     #{i} #{long}\n")]
    end

    log = IO.iodata_to_binary([Enum.map(1..30, block), "1312 tests, 30 failures\n"])
    logs = for n <- 1..6, do: %{name: "job #{n}", log: log}

    answer = CILog.answer("conductor#1", "c0ffee1", "failure", logs)
    assert String.length(Jason.encode!(answer)) <= @bound

    # Each job keeps its name and its result line; the blocks that do not fit are counted.
    assert length(answer.jobs) == 6

    for job <- answer.jobs do
      assert job.result == ["1312 tests, 30 failures"]
      assert job.left_out + length(job.failures) == 30
      # Each line holds 400 characters at most, then the mark of the cut.
      for line <- String.split(Enum.join(job.failures, "\n"), "\n"),
          do: assert(String.length(line) <= 400 + String.length(" [cut]"))
    end
  end

  test "jobs that do not fit even with no block and no last line are left out, and the summary names them" do
    result = String.duplicate("1 test, 1 failure ", 22)

    logs =
      for n <- 1..300, do: %{name: "the job #{n} of a CI workflow with a long name", log: result}

    answer = CILog.answer("conductor#1", "c0ffee1", "failure", logs)
    assert String.length(Jason.encode!(answer)) <= @bound
    assert length(answer.jobs) < 300
    assert answer.summary =~ "Left out for size: the job "
  end

  test "a job whose name alone overflows its share is left out from the end, and the summary names it" do
    # The summary names each failed job, so a 15,000-character name costs its share twice: the count of the sizes
    # keeps both jobs, but the long one cannot fit its share, and the answer leaves it out.
    long_name = String.duplicate("n", 15_000)

    block = fn n ->
      ["  #{n}) test #{n} (T)\n" | List.duplicate("     #{String.duplicate("x", 300)}\n", 30)]
    end

    log = IO.iodata_to_binary([Enum.map(1..20, block), "1 test, 1 failure\n"])
    logs = [%{name: "short", log: log}, %{name: long_name, log: log}]

    answer = CILog.answer("conductor#1", "c0ffee1", "failure", logs)
    assert String.length(Jason.encode!(answer)) <= @bound
    assert [%{name: "short", result: ["1 test, 1 failure"]}] = answer.jobs
    assert String.ends_with?(answer.summary, "Left out for size: #{long_name}.")
  end

  # The excerpt of one failed job whose log is `log`, as the answer of a red CI holds it.
  defp excerpt(log) do
    %{jobs: [job]} =
      CILog.answer("conductor#1", "c0ffee1", "failure", [%{name: "test", log: log}])

    job
  end
end
