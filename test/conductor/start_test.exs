defmodule Conductor.StartTest do
  # dendral/conductor#43: the logic of `mix conductor.start`. Each test replaces each outside effect of
  # Conductor.Start.run/1 with an option, so no test calls a real tmux, mix or git.
  use ExUnit.Case, async: true

  alias Conductor.Start
  alias Conductor.Start.Boot
  alias Conductor.StartCommand
  alias Conductor.Test.OldSession

  @moduletag :tmp_dir

  # A run with no old session, and each line said sent to the test.
  defp start(tmp, opts) do
    test = self()

    cmd = fn
      "tmux", ["has-session" | _] -> {"can't find session: conductor", 1}
      "git", _ -> {"abc1234\n", 0}
      _, _ -> {"", 0}
    end

    defaults = [
      env: %{"HOME" => tmp, "PATH" => "/no/such/folder"},
      cmd: cmd,
      build: fn run, env ->
        send(test, {:built, run, env})
        :ok
      end,
      migrate: fn run, env ->
        send(test, {:migrated, run, env})
        :ok
      end,
      say: &send(test, {:said, &1}),
      boot:
        &Boot.at_start(
          &1,
          StartCommand.boot_tools("yes", fn
            {:systemctl, args} -> send(test, {:systemctl, args})
            _ -> :ok
          end)
        ),
      browser: fn _env -> [] end
    ]

    Start.run(Keyword.merge(defaults, opts))
  end

  defp said do
    receive do
      {:said, line} -> [line | said()]
    after
      0 -> []
    end
  end

  defp exported(tmp),
    do:
      Regex.scan(~r/^export (\w+)=/m, File.read!(tmp <> "/conductor/blue.env"),
        capture: :all_but_first
      )

  describe "the env file" do
    test "one: the names of ADR 0009 item 5 and the one token that is set, mode 600", %{
      tmp_dir: tmp
    } do
      env = %{"HOME" => tmp, "PATH" => "/bin", "GITEA_TOKEN" => "read-x", "GITEA_URL" => ""}
      assert :ok = start(tmp, env: env)
      assert_received {:built, run, [{"MIX_ENV", "prod"}]}
      assert run == tmp <> "/conductor/blue"
      assert_received {:migrated, ^run, migrate_env}
      assert {"DATABASE_PATH", tmp <> "/conductor/conductor.db"} in migrate_env

      assert List.flatten(exported(tmp)) ==
               ~w(PATH HOME PORT ENGINEER_FOLDER BOARD_POLLER_ENABLED CONDUCTOR_COPY DATABASE_PATH PHX_SERVER) ++
                 ~w(SECRET_KEY_BASE GITEA_TOKEN)

      assert {:ok, %File.Stat{mode: mode}} = File.stat(tmp <> "/conductor/blue.env")
      assert Bitwise.band(mode, 0o777) == 0o600

      conductor = StartCommand.conductor_env(%{home: tmp})
      assert conductor["GITEA_TOKEN"] == "read-x"
      assert conductor["PORT"] == "4011"
      assert conductor["CONDUCTOR_COPY"] == "blue"
      assert conductor["DATABASE_PATH"] == tmp <> "/conductor/conductor.db"
      assert conductor["BOARD_POLLER_ENABLED"] == "true"
      assert conductor["ENGINEER_FOLDER"] == tmp <> "/conductor-engineers"
      assert File.dir?(tmp <> "/conductor-engineers")
    end

    test "many: each setting that is set, once, in the order of .env.example, and a value with quotes and dollar signs reads back the same; no standby",
         %{
           tmp_dir: tmp
         } do
      odd = ~s(it's "x" \\#{<<36>>}y\nz)

      tokens =
        ~w(CONDUCTOR_OWNER GITEA_URL GITEA_ORG GITEA_PROJECT GITEA_TOKEN ENGINEER_REPO_BASE) ++
          ~w(GITEA_REVIEWER_TOKEN GITEA_WEBHOOK_SECRET)

      env =
        Map.merge(
          %{"HOME" => tmp, "PATH" => "/bin", "PORT" => "4999", "CONDUCTOR_STANDBY" => "abc1234"},
          Map.new(tokens, &{&1, odd})
        )

      assert :ok = start(tmp, env: env)

      assert List.flatten(exported(tmp)) ==
               ~w(PATH HOME PORT ENGINEER_FOLDER BOARD_POLLER_ENABLED CONDUCTOR_COPY DATABASE_PATH PHX_SERVER) ++
                 ~w(SECRET_KEY_BASE) ++ tokens

      conductor = StartCommand.conductor_env(%{home: tmp})
      assert Enum.all?(tokens, &(conductor[&1] == odd))
      assert conductor["PORT"] == "4999"
    end

    test "no value reaches the output, and a missing merge token gives one warning that names it",
         %{tmp_dir: tmp} do
      env = %{"HOME" => tmp, "PATH" => "/bin", "GITEA_TOKEN" => "read-secret"}
      assert :ok = start(tmp, env: env)
      lines = said()

      refute Enum.any?(lines, &(&1 =~ "read-secret"))
      assert [warning] = Enum.filter(lines, &(&1 =~ "start: warning"))
      assert warning =~ "GITEA_REVIEWER_TOKEN"

      assert Enum.any?(
               lines,
               &(&1 =~ "runs at abc1234 of master in the tmux session conductor, port 4011")
             )
    end
  end

  describe "the wait for the old Conductor" do
    defp old_session(pids) do
      fn
        "tmux", ["has-session" | _] -> {"", 0}
        "tmux", ["list-panes" | _] -> {Enum.map_join(pids, &"#{&1}\n"), 0}
        "git", _ -> {"abc1234\n", 0}
        _, _ -> {"", 0}
      end
    end

    test "boundaries: it asks at most once each 500 ms of wait_ms, then refuses and names the process",
         %{
           tmp_dir: tmp
         } do
      {:ok, asked} = Agent.start_link(fn -> 0 end)
      alive? = fn "4242" -> Agent.get_and_update(asked, &{true, &1 + 1}) end

      assert {:error, reason} =
               start(tmp, cmd: old_session([4242]), alive?: alive?, wait_ms: 1_000)

      assert reason =~ "process 4242"
      assert Agent.get(asked, & &1) == 3
      refute File.exists?(tmp <> "/conductor/blue.env")
    end

    test "one: a process that exits within the wait lets the new Conductor start", %{tmp_dir: tmp} do
      {:ok, calls} = Agent.start_link(fn -> 0 end)
      alive? = fn _pid -> Agent.get_and_update(calls, &{&1 < 1, &1 + 1}) end

      assert :ok = start(tmp, cmd: old_session([4242]), alive?: alive?, wait_ms: 15_000)
      assert Agent.get(calls, & &1) == 2
    end

    test "interfaces: the default check reads /proc, with no kill program", %{tmp_dir: tmp} do
      old = Port.open({:spawn_executable, System.find_executable("sleep")}, args: ["600"])
      {:os_pid, live} = Port.info(old, :os_pid)
      on_exit(fn -> System.cmd("sh", ["-c", "kill #{live}"]) end)

      # The child waits for one line, so its port is still open when the test reads its number (conductor#445).
      {gone, dead} = OldSession.child_that_waits()
      OldSession.end_child(gone)

      assert :ok = start(tmp, cmd: old_session([dead]), wait_ms: 0)
      assert {:error, reason} = start(tmp, cmd: old_session([dead, live]), wait_ms: 0)
      assert reason =~ "process #{live}"
    end
  end

  describe "the new session" do
    test "exceptions: a tmux that does not start the session gives an error with its output, and no env file",
         %{tmp_dir: tmp} do
      cmd = fn
        "tmux", ["has-session" | _] -> {"", 1}
        "tmux", ["new-session" | _] -> {"no server\n", 1}
        _, _ -> {"", 0}
      end

      assert {:error, "tmux did not start the session conductor: no server"} =
               start(tmp, cmd: cmd)

      assert "start: tmux did not start the session conductor: no server" in said()
      refute File.exists?(tmp <> "/conductor/blue.env")
    end
  end

  describe "the Mix task" do
    test "loads the config only, so it never starts Conductor and its Poller" do
      assert Mix.Task.requirements(Mix.Tasks.Conductor.Start) == ["app.config"]
    end

    test "exceptions: an argument gives the usage line" do
      assert_raise Mix.Error, ~r/usage: mix conductor.start/, fn ->
        Mix.Tasks.Conductor.Start.run(["now"])
      end
    end
  end

  # conductor#40: the first start of Blue moves the database of the old run copy.
  describe "the database of the first start" do
    defp old_db(tmp) do
      old = Path.join(tmp, "conductor-run/conductor_dev.db")
      File.mkdir_p!(Path.dirname(old))
      File.write!(old, "the Cards")
      File.write!(old <> "-wal", "the last writes")
      old
    end

    # A session conductor that runs: when its stop comes, the new database must not be there yet.
    defp stop_checks_no_database(tmp) do
      test = self()
      db = Path.join(tmp, "conductor/conductor.db")

      fn
        "tmux", ["has-session" | _] ->
          {"", 0}

        "tmux", ["list-panes" | _] ->
          {"", 0}

        "tmux", ["kill-session" | _] ->
          send(test, {:at_stop, File.exists?(db)})
          {"", 0}

        "git", _ ->
          {"abc1234\n", 0}

        _, _ ->
          {"", 0}
      end
    end

    test "after the old session stops, it copies the old database and its WAL file, then migrates",
         %{tmp_dir: tmp} do
      old_db(tmp)
      test = self()
      db = Path.join(tmp, "conductor/conductor.db")

      migrate = fn _run, _env ->
        send(test, {:migrated, File.read(db)})
        :ok
      end

      assert :ok = start(tmp, cmd: stop_checks_no_database(tmp), migrate: migrate)
      assert_received {:at_stop, false}
      assert_received {:migrated, {:ok, "the Cards"}}
      assert File.read!(db <> "-wal") == "the last writes"

      assert "start: copied the database #{tmp}/conductor-run/conductor_dev.db to #{db}." in said()
    end

    test "a database at DATABASE_PATH stays as it is", %{tmp_dir: tmp} do
      old_db(tmp)
      db = Path.join(tmp, "conductor/conductor.db")
      File.mkdir_p!(Path.dirname(db))
      File.write!(db, "the newer Cards")

      assert :ok = start(tmp, [])
      assert File.read!(db) == "the newer Cards"
    end

    test "a copy that fails in its middle leaves no database, so the next start copies again", %{
      tmp_dir: tmp
    } do
      old = old_db(tmp)
      # The WAL file cannot be copied: it is a folder.
      File.rm!(old <> "-wal")
      File.mkdir_p!(old <> "-wal")
      db = Path.join(tmp, "conductor/conductor.db")

      assert {:error, reason} = start(tmp, [])
      assert reason =~ "was not copied"
      refute File.exists?(db)

      File.rmdir!(old <> "-wal")
      File.write!(old <> "-wal", "the last writes")
      assert :ok = start(tmp, [])
      assert File.read!(db) == "the Cards"
      assert File.read!(db <> "-wal") == "the last writes"
    end

    test "a copy that fails starts nothing, and says why", %{tmp_dir: tmp} do
      old_db(tmp)
      # The folder of the new database is a file: the copy cannot write there.
      File.write!(Path.join(tmp, "conductor"), "")
      test = self()

      cmd = fn
        "tmux", ["new-session" | _] = args ->
          send(test, {:started, args})
          {"", 0}

        "tmux", ["has-session" | _] ->
          {"", 1}

        _, _ ->
          {"", 0}
      end

      assert {:error, reason} = start(tmp, cmd: cmd)
      assert reason =~ "was not copied to #{tmp}/conductor/conductor.db"
      assert reason =~ "Conductor does not start."
      refute_received {:started, _args}
      refute_received {:migrated, _run, _env}
    end
  end

  # conductor#188: the start builds and migrates the release of Blue, and starts it.
  describe "the release" do
    test "a build that fails stops nothing, migrates nothing and starts nothing, and says why", %{
      tmp_dir: tmp
    } do
      test = self()

      cmd = fn program, args ->
        send(test, {:cmd, [program | args]})
        {"", 0}
      end

      build = fn _run, _env ->
        {:error, "mix release failed with exit 1. Conductor does not start."}
      end

      assert {:error, reason} = start(tmp, cmd: cmd, build: build)
      assert ("start: " <> reason) in said()
      refute_received {:cmd, ["tmux" | _args]}
      refute_received {:migrated, _run, _env}
      refute File.exists?(tmp <> "/conductor/blue.env")
    end

    test "a migration that fails starts no session", %{tmp_dir: tmp} do
      test = self()

      cmd = fn program, args ->
        send(test, {:cmd, [program | args]})
        {"", 0}
      end

      migrate = fn _run, _env ->
        {:error, "the migration failed with exit 1. Conductor does not start."}
      end

      assert {:error, "the migration failed" <> _} = start(tmp, cmd: cmd, migrate: migrate)
      refute_received {:cmd, ["tmux", "new-session" | _args]}
    end

    test "the session runs the server of the release", %{tmp_dir: tmp} do
      test = self()

      cmd = fn
        "git", _ ->
          {"abc1234\n", 0}

        program, args ->
          send(test, {:cmd, [program | args]})
          {"", 1}
      end

      start(tmp, cmd: cmd)
      assert_received {:cmd, ["tmux", "new-session" | args]}

      # The tests start the stand-in server of config/test.exs; config/config.exs gives the release's
      # (test/conductor/runtime/deploy_test.exs).
      assert Enum.join(args, " ") =~ ~r/ #{StartCommand.server()}\z/
    end

    test "the first start makes the secret key, mode 600, and each later start reads the same key",
         %{
           tmp_dir: tmp
         } do
      env = %{"HOME" => tmp, "PATH" => "/bin"}
      assert :ok = start(tmp, env: env)
      key_file = tmp <> "/conductor/secret-key-base"
      assert {:ok, %File.Stat{mode: mode}} = File.stat(key_file)
      assert Bitwise.band(mode, 0o777) == 0o600
      key = String.trim(File.read!(key_file))
      assert byte_size(key) >= 64
      assert StartCommand.conductor_env(%{home: tmp})["SECRET_KEY_BASE"] == key

      assert :ok = start(tmp, env: env)
      assert StartCommand.conductor_env(%{home: tmp})["SECRET_KEY_BASE"] == key
      refute Enum.any?(said(), &(&1 =~ key))
    end

    test "a SECRET_KEY_BASE of the env comes first, and no key file is made", %{tmp_dir: tmp} do
      env = %{"HOME" => tmp, "PATH" => "/bin", "SECRET_KEY_BASE" => "from-the-env"}
      assert :ok = start(tmp, env: env)
      assert StartCommand.conductor_env(%{home: tmp})["SECRET_KEY_BASE"] == "from-the-env"
      refute File.exists?(tmp <> "/conductor/secret-key-base")
    end

    test "a key file that cannot be written starts nothing, and names the file", %{tmp_dir: tmp} do
      # The key file is a folder: it cannot be read as a key.
      File.mkdir_p!(tmp <> "/conductor/secret-key-base")
      assert {:error, reason} = start(tmp, [])
      assert reason =~ "the key file #{tmp}/conductor/secret-key-base was not read or written"
      refute File.exists?(tmp <> "/conductor/blue.env")
    end
  end

  describe "the start at boot (conductor#215)" do
    test "each start installs the unit of the run copy and enables it", %{tmp_dir: tmp} do
      assert :ok = start(tmp, [])
      assert_received {:systemctl, ["daemon-reload"]}
      assert_received {:systemctl, ["enable", "conductor.service"]}

      assert File.read!(tmp <> "/.config/systemd/user/conductor.service") ==
               File.read!("priv/systemd/conductor.service")
    end

    test "a machine with no systemd starts Conductor, with a warning", %{tmp_dir: tmp} do
      assert :ok =
               start(tmp,
                 boot:
                   &Boot.at_start(&1, %{systemctl: fn _args -> {"no systemctl on PATH", 127} end})
               )

      lines = said()

      assert ("start: warning: Conductor does not start at boot: systemctl --user daemon-reload exited 127: " <>
                "no systemctl on PATH") in lines

      assert Enum.any?(lines, &(&1 =~ "start: Conductor runs at"))
    end

    test "a unit folder that cannot be written is a warning that names the file", %{tmp_dir: tmp} do
      File.write!(tmp <> "/.config", "a file, not a folder")
      assert :ok = start(tmp, [])
      refute_received {:systemctl, _}
      assert [warning] = Enum.filter(said(), &(&1 =~ "warning: Conductor does not start at boot"))
      assert warning =~ "/.config/systemd/user/conductor.service was not written"
    end
  end

  describe "the root step and the opt-out of the boot start (conductor#293)" do
    # The tools that each pass, with lingering on, and each call sent to the test.
    defp tools(overrides \\ %{}) do
      test = self()
      Map.merge(StartCommand.boot_tools("yes", &send(test, &1)), overrides)
    end

    defp env(tmp), do: %{"HOME" => tmp, "USER" => "ada"}

    test "lingering on: the start says nothing of the boot start", %{tmp_dir: tmp} do
      assert Boot.at_start(env(tmp), tools()) == []
      assert_received {:loginctl, ["show-user", "ada", "--property=Linger", "--value"]}
    end

    test "exceptions: a loginctl that fails is a warning, and the unit stays enabled", %{
      tmp_dir: tmp
    } do
      assert [
               "warning: loginctl show-user ada exited 1: Failed to get user: No such user. Lingering was not checked."
             ] =
               Boot.at_start(
                 env(tmp),
                 tools(%{loginctl: fn _ -> {"Failed to get user: No such user\n", 1} end})
               )

      assert_received {:systemctl, ["enable", "conductor.service"]}
    end

    test "off with no unit installed writes the marker and calls no systemctl", %{tmp_dir: tmp} do
      assert [line] = Boot.off(env(tmp), tools())
      assert line =~ "make boot-on"
      assert File.exists?(tmp <> "/conductor/boot-off")
      refute_received {:systemctl, _}
    end

    test "exceptions: a disable that fails is a warning, and the boot start stays off at the next start",
         %{
           tmp_dir: tmp
         } do
      assert [] = Boot.at_start(env(tmp), tools())

      failing =
        tools(%{
          systemctl: fn args ->
            {"Failed to disable", if(args == ["disable", "conductor.service"], do: 1, else: 0)}
          end
        })

      assert [
               "warning: systemctl --user disable conductor.service exited 1: Failed to disable",
               _off
             ] =
               Boot.off(env(tmp), failing)

      assert [line] = Boot.at_start(env(tmp), tools())
      assert line =~ "the boot start is off"
    end

    test "exceptions: on with no systemd says why, and deletes the marker", %{tmp_dir: tmp} do
      Boot.off(env(tmp), tools())
      none = %{systemctl: fn _ -> {"no systemctl on PATH", 127} end}

      assert [
               "warning: Conductor does not start at boot: systemctl --user daemon-reload exited 127: no systemctl on PATH"
             ] =
               Boot.on(env(tmp), none)

      refute File.exists?(tmp <> "/conductor/boot-off")
    end

    test "the Mix task: an argument other than off or on gives the usage line" do
      assert_raise Mix.Error, "usage: mix conductor.boot off|on", fn ->
        Mix.Tasks.Conductor.Boot.run(["sideways"])
      end
    end
  end
end
