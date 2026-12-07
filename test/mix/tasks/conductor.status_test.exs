defmodule Mix.Tasks.Conductor.StatusTest do
  # conductor#132: the status command when no copy holds the lock. The scenario of the working copy is in
  # test/features/conductor_132_test.exs. Not async: the tests change the Deploy config and the Mix shell.
  use ExUnit.Case, async: false

  alias Conductor.Runtime.Deploy

  @moduletag :tmp_dir

  setup %{tmp_dir: tmp} do
    old = Application.fetch_env!(:conductor, Deploy)
    Application.put_env(:conductor, Deploy, Keyword.merge(old, home: tmp, front_door: nil))
    Mix.shell(Mix.Shell.Process)

    on_exit(fn ->
      Application.put_env(:conductor, Deploy, old)
      Mix.shell(Mix.Shell.IO)
    end)

    File.mkdir_p!(Path.join(tmp, "lock"))
    File.chmod!(Path.join(tmp, "lock"), 0o700)
    {:ok, lock: Path.join(tmp, "lock/conductor.lock")}
  end

  defp status do
    Mix.Tasks.Conductor.Status.run([])
    assert_received {:mix_shell, :info, [said]}
    said
  end

  test "says that no copy holds the lock when there is no lock file" do
    assert status() == "status: no copy holds the lock"
  end

  test "names no copy for the line that a copy left when it let go of the lock", %{lock: lock} do
    File.write!(lock, "blue abc123\n")
    assert status() == "status: no copy holds the lock"
  end

  test "names the copy and no front door when the config has none", %{lock: lock} do
    # The test process holds the lock; the kernel frees it when the test process exits.
    {:ok, _holder} = Conductor.Adapters.Shell.lock(lock)
    File.write!(lock, "green abc123\n")
    assert status() == "status: Green works on port 4012 at commit abc123"
  end
end
