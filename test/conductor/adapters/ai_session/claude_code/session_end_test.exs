defmodule Conductor.Adapters.AISession.ClaudeCode.SessionEndTest do
  @moduledoc """
  The report of the end of an Engineer session, priv/adapters/claude_code/session_end.exs (conductor#117), run as the
  session wrapper runs it. No API listens at the addresses of these tests, so each report goes to the log; the
  feature test of conductor#117 sends the reports to a real API.
  """
  use ExUnit.Case, async: true

  @moduletag :tmp_dir

  @report Path.expand("priv/adapters/claude_code/session_end.exs")

  test "a report that no address takes goes to the log, with the Card, the exit code, the start and each reason",
       %{
         tmp_dir: tmp
       } do
    File.write!(Path.join(tmp, "token"), "a token\n")
    assert {_out, 0} = report(tmp, "http://127.0.0.1:9,http://127.0.0.1:19", "137")
    log = File.read!(Path.join(tmp, "session.log"))

    assert log =~
             ~s(1796400000 not sent: ) <>
               ~s({"started_at":1796400000,"card":"conductor#1","exit_code":137})

    assert log =~ "http://127.0.0.1:9 did not answer"
    assert log =~ "http://127.0.0.1:19 did not answer"
  end

  test "each report adds one line to the log", %{tmp_dir: tmp} do
    for code <- ["0", "1"], do: report(tmp, "http://127.0.0.1:9", code)

    assert [_one, _two] =
             String.split(File.read!(Path.join(tmp, "session.log")), "\n", trim: true)
  end

  test "a token file that is not there is in the log of the report", %{tmp_dir: tmp} do
    assert {_out, 0} = report(tmp, "http://127.0.0.1:9", "0")
    assert File.read!(Path.join(tmp, "session.log")) =~ "no token in #{tmp}/token"
  end

  defp report(tmp, addresses, exit_code) do
    System.cmd(
      System.find_executable("elixir"),
      ["--erl", "+Bi", @report, "conductor#1", Path.join(tmp, "token")] ++
        [Path.join(tmp, "session.log"), "1.0", addresses, "1796400000", exit_code],
      stderr_to_stdout: true
    )
  end
end
