defmodule Conductor.Runtime.LoginWatchTest do
  # conductor#564: Conductor copies the Claude login to each running Engineer when the login file changes, never on a
  # timer. The watch hands each change of the file to `run` once; a change of another file of the folder runs nothing.
  use ExUnit.Case, async: true

  alias Conductor.Runtime.LoginWatch

  @moduletag :tmp_dir

  # A watch of `login` whose `run` tells the test, with a fake watcher: the test sends the events that inotify sends.
  defp watch(login) do
    test = self()

    start_supervised!(
      {LoginWatch,
       path: login,
       run: fn -> send(test, :copied) end,
       settle: 20,
       watch: fn _dir -> {:ok, test} end}
    )
  end

  defp event(watch, path, events), do: send(watch, {:file_event, self(), {path, events}})

  test "Zero: with no change of the login file, the watch copies nothing", %{tmp_dir: tmp} do
    watch = watch(Path.join(tmp, ".credentials.json"))
    _state = :sys.get_state(watch)
    refute_receive :copied, 100
  end

  test "One: a change of the login file copies the login once", %{tmp_dir: tmp} do
    login = Path.join(tmp, ".credentials.json")
    watch = watch(login)

    event(watch, login, [:modified, :closed])
    assert_receive :copied
    refute_receive :copied, 100
  end

  test "Many: the events of one write copy the login once, and a later write copies it again", %{
    tmp_dir: tmp
  } do
    login = Path.join(tmp, ".credentials.json")
    watch = watch(login)

    # Claude Code writes a temporary file and renames it over the login: inotify gives several events.
    event(watch, login <> ".tmp", [:created])
    event(watch, login, [:moved_to])
    event(watch, login, [:modified, :closed])
    assert_receive :copied
    refute_receive :copied, 100

    event(watch, login, [:modified, :closed])
    assert_receive :copied
  end

  test "Boundaries: a change of another file of the folder copies nothing", %{tmp_dir: tmp} do
    watch = watch(Path.join(tmp, ".credentials.json"))
    event(watch, Path.join(tmp, "settings.json"), [:modified])
    refute_receive :copied, 100
  end

  test "Exceptions: a watcher that cannot start logs the error, and the watch copies nothing", %{
    tmp_dir: tmp
  } do
    log =
      ExUnit.CaptureLog.capture_log(fn ->
        start_supervised!(
          {LoginWatch,
           path: Path.join(tmp, ".credentials.json"),
           run: fn -> send(self(), :copied) end,
           watch: fn _dir -> :ignore end}
        )
      end)

    assert log =~ "Conductor cannot watch the Claude login"
  end
end
