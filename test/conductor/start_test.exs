defmodule Conductor.StartTest do
  # dendral/conductor#43: the logic of `mix conductor.start`. Each test replaces each outside effect of
  # Conductor.Start.run/1 with an option, so no test calls a real tmux, mix or git.
  use ExUnit.Case, async: true

  alias Conductor.Start
  alias Conductor.StartCommand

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
      migrate: fn -> send(test, :migrated) end,
      say: &send(test, {:said, &1})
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
      assert_received :migrated

      assert List.flatten(exported(tmp)) ==
               ~w(PATH HOME PORT ENGINEER_FOLDER BOARD_POLLER_ENABLED CONDUCTOR_COPY DATABASE_PATH GITEA_TOKEN)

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

    test "many: each token name that is set, and a value with quotes and dollar signs reads back the same",
         %{
           tmp_dir: tmp
         } do
      odd = ~s(it's "x" \\#{<<36>>}y\nz)

      tokens =
        ~w(GITEA_URL GITEA_TOKEN GITEA_REVIEWER_TOKEN harness_gitea_tech_lead_token harness_gitea_reviewer_token)

      env =
        Map.merge(
          %{"HOME" => tmp, "PATH" => "/bin", "PORT" => "4999"},
          Map.new(tokens, &{&1, odd})
        )

      assert :ok = start(tmp, env: env)

      assert List.flatten(exported(tmp)) ==
               ~w(PATH HOME PORT ENGINEER_FOLDER BOARD_POLLER_ENABLED CONDUCTOR_COPY DATABASE_PATH) ++
                 tokens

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
      assert [warning] = Enum.filter(lines, &(&1 =~ "warning"))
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

      gone = Port.open({:spawn_executable, System.find_executable("true")}, [:exit_status])
      {:os_pid, dead} = Port.info(gone, :os_pid)
      assert_receive {^gone, {:exit_status, 0}}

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
end
