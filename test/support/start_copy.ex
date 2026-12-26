defmodule Conductor.Test.StartCopy do
  @moduledoc """
  The new copy of a start, for the tests of `conductor start` (conductor#738): shell lines that a test puts into the
  unit that the stand-in systemctl runs (`ExecStart=` or `ExecReload=`). Each line returns at once, as the start of a
  real copy does, and leaves a process that boots. The stand-in tmux (test/fixtures/shell/tmux) reads the session
  `conductor` of the copy from the file `sessions`.
  """

  import ExUnit.Callbacks, only: [on_exit: 1]

  @commit "abc1234def"

  @doc "A copy that takes the Lock of the home `home` after `secs` seconds, and holds it until the test ends."
  def works(home, sessions, secs \\ 0, commit \\ @commit) do
    lock = Path.join(home, "conductor/lock/conductor.lock")
    release = Path.expand("test/fixtures/shell/release")
    background(home, sessions, "sleep #{secs}; exec '#{release}' '#{lock}' blue #{commit}")
  end

  @doc """
  A copy that takes the Lock only after the command began to wait for it: the command asks tmux for the session of the
  copy in its wait and at no other time, and the stand-in tmux writes that call to its log. A fixed time would lose the
  race on a busy CI runner.
  """
  def works_once_awaited(home, sessions) do
    lock = Path.join(home, "conductor/lock/conductor.lock")
    release = Path.expand("test/fixtures/shell/release")
    log = Path.join(home, "tmux.log")
    awaited = "until grep -q has-session '#{log}' 2>/dev/null; do sleep 0.05; done"
    background(home, sessions, "#{awaited}; exec '#{release}' '#{lock}' blue #{@commit}")
  end

  @doc "A copy that holds the Lock at once, and writes its name into the Lock file only after one second."
  def works_unnamed(home, sessions) do
    lock = Path.join(home, "conductor/lock/conductor.lock")

    copy =
      "exec 9<>'#{lock}'; flock 9; sleep 1; echo 'blue #{@commit}' > '#{lock}'; exec sleep 60"

    # The line ends once the copy holds the Lock, so the first look of the command finds it held.
    background(home, sessions, copy) <>
      "; until [ -e '#{lock}' ] && ! flock -n '#{lock}' true; do sleep 0.05; done"
  end

  @doc """
  A copy that starts while another process holds the Lock, as the command does for an instant at each look. That
  process lets go one second after the copy started, so the first try of the copy finds the Lock held.
  """
  def works_after_a_look(home, sessions) do
    lock = Path.join(home, "conductor/lock/conductor.lock")
    log = Path.join(home, "conductor/copies.log")
    started = "until [ -s '#{log}' ]; do sleep 0.05; done; sleep 1"
    copy = works(home, sessions)

    "( exec 9<>'#{lock}'; flock 9; #{started} ) > /dev/null 2>&1 & " <>
      "until [ -e '#{lock}' ] && ! flock -n '#{lock}' true; do sleep 0.05; done; " <> copy
  end

  @doc "A copy that writes `lines` into its server log after one second, and ends with no Lock."
  def crashes(home, sessions, lines) do
    text = Path.join(home, "crash.txt")
    File.write!(text, Enum.map_join(lines, &(&1 <> "\n")))
    log = Path.join(home, "conductor/server-blue.log")
    background(home, sessions, "sleep 1; cat '#{text}' >> '#{log}'; : > '#{sessions}'")
  end

  @doc "A copy that runs on and never takes the Lock."
  def hangs(home, sessions), do: background(home, sessions, "exec sleep 60")

  # The line writes the process ID, so the end of the test ends the process: the CI image has no `kill` program, so
  # the builtin of sh sends TERM.
  defp background(home, sessions, script) do
    File.mkdir_p!(Path.join(home, "conductor/lock"))
    pid = Path.join(home, "copy-#{System.unique_integer([:positive])}.pid")
    on_exit(fn -> System.cmd("sh", ["-c", "kill $(cat '#{pid}')"], stderr_to_stdout: true) end)
    "echo conductor > '#{sessions}'; ( #{script} ) > /dev/null 2>&1 & echo $! > '#{pid}'"
  end
end
