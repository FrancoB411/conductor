defmodule Conductor.Runtime.LoginWatchTest do
  # conductor#564: Conductor copies the Claude login to each running Engineer when the login file changes, never on a
  # timer. The watch hands each change of the file to `run` once; a change of another file of the folder runs nothing.
  # Not async: the Exceptions test empties the PATH, so no other test may start a program meanwhile.
  use ExUnit.Case, async: false

  alias Conductor.Runtime.LoginWatch

  @moduletag :tmp_dir

  # A watch of `login` whose `run` tells the test. The test sends the events that inotify sends, in the form of
  # `FileSystem`; the real watcher of the empty folder sends none.
  defp watch(login) do
    test = self()
    start_supervised!({LoginWatch, path: login, run: fn -> send(test, :copied) end})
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

  test "Exceptions: with no inotifywait on the PATH, the watch logs the error and copies nothing",
       %{
         tmp_dir: tmp
       } do
    path = System.get_env("PATH")
    on_exit(fn -> System.put_env("PATH", path) end)
    System.put_env("PATH", tmp)

    log =
      ExUnit.CaptureLog.capture_log(fn ->
        _watch = watch(Path.join(tmp, ".credentials.json"))
      end)

    assert log =~ "Conductor cannot watch the Claude login"
    refute_receive :copied, 100
  end

  test "Boundaries: the end of the watcher copies nothing", %{tmp_dir: tmp} do
    watch = watch(Path.join(tmp, ".credentials.json"))
    send(watch, {:file_event, self(), :stop})
    refute_receive :copied, 100
  end

  test "Interfaces: inotify gives each write of the login file to the watch", %{tmp_dir: tmp} do
    login = Path.join(tmp, ".credentials.json")
    test = self()

    start_supervised!({LoginWatch, path: login, run: fn -> send(test, :copied) end})

    # inotifywait watches the folder only once it has started, and tells the watch nothing then: the test writes the
    # login again until a copy comes, for at most 5 seconds.
    copied? =
      Enum.any?(1..25, fn n ->
        File.write!(login, ~s({"claudeAiOauth": {"accessToken": "new #{n}"}}))

        receive do
          :copied -> true
        after
          200 -> false
        end
      end)

    assert copied?
  end

  test "children/3: one watch of each login file while the Pollers run, and none while they do not" do
    run = fn -> :ok end

    assert [%{id: {LoginWatch, "/a/login.json"}, start: {LoginWatch, :start_link, [opts]}}] =
             LoginWatch.children([enabled: true], ["/a/login.json"], run)

    assert opts == [path: "/a/login.json", run: run]
    assert LoginWatch.children([enabled: false], ["/a/login.json"], run) == []
    assert LoginWatch.children([], ["/a/login.json"], run) == []
  end
end
