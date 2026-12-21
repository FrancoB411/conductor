defmodule Conductor.SetupSessionHelperTest do
  @moduledoc """
  The root setup of Conductor (scripts/setup-session-helper.sh, conductor#107, conductor#622). The one-time setup
  (`on`) installs the root copy, the unit conductor, and runs the root step (`repair`). The root step installs the
  helper, the Podman pin, a sudo rule that pins the helper by its sha256, and the command `conductor`.

  It keeps the rule "The root step runs only a root-owned file" (conductor#622): the unit runs the root step only from
  the root copy, and the root step refuses to run from a file that root does not own or that others can write. It also
  checks that the script states the bound of the root step: four files and one group (guides/architecture/capacity.md).

  The test runs the script in its test mode, which needs no root and writes under a temporary folder, with the stand-in
  systemctl (test/fixtures/shell/systemd/systemctl) first on PATH.
  """

  use ExUnit.Case, async: true

  @script Path.expand("scripts/setup-session-helper.sh")

  # A folder of its own: the path goes into the unit, which takes no comma of a test name in a path.
  setup do
    tmp =
      Path.join(System.tmp_dir!(), "setup-session-helper-#{System.unique_integer([:positive])}")

    File.mkdir_p!(tmp)
    on_exit(fn -> File.rm_rf!(tmp) end)
    %{tmp_dir: tmp}
  end

  defp env(tmp, extra) do
    [
      {"SETUP_HELPER_TEST", "1"},
      {"SETUP_HELPER_ROOT", tmp},
      {"SETUP_HELPER_HOME", Path.join(tmp, "home/conductor")},
      {"PODMAN", "/nix/store/0000-podman/bin/podman"},
      {"PATH", Path.expand("test/fixtures/shell/systemd") <> ":" <> System.get_env("PATH")},
      {"FAKE_SYSTEMD_UNIT", Path.join(tmp, "etc/systemd/system/conductor.service")},
      {"FAKE_SYSTEMD_STATE", Path.join(tmp, "systemd.state")},
      {"FAKE_SYSTEMD_LOG", Path.join(tmp, "systemd.log")}
    ] ++ extra
  end

  defp setup_helper(tmp, args, extra \\ []),
    do: System.cmd(@script, args, env: env(tmp, extra), stderr_to_stdout: true)

  # The root step, as the unit runs it: the script of the root copy.
  defp root_step(tmp, extra \\ []),
    do:
      System.cmd(root_copy(tmp, "setup-session-helper.sh"), ["repair", "conductor"],
        env: env(tmp, extra),
        stderr_to_stdout: true
      )

  defp root_copy(tmp, file), do: Path.join(tmp, "usr/local/lib/conductor/" <> file)
  defp helper(tmp), do: Path.join(tmp, "opt/dendral-session-helper/session-user-root.sh")
  defp rule(tmp), do: Path.join(tmp, "etc/sudoers.d/conductor-card-users")
  defp tools(tmp), do: Path.join(tmp, "opt/dendral-session-helper/session-tools.conf")
  defp command(tmp), do: Path.join(tmp, "usr/local/bin/conductor")
  defp unit(tmp), do: Path.join(tmp, "etc/systemd/system/conductor.service")

  # visudo of the machine. A missing visudo gives no verdict, so the test fails: the stage ci of the Dockerfile installs
  # the package sudo, which holds it.
  defp visudo,
    do:
      System.find_executable("visudo") || existing("/usr/sbin/visudo") ||
        flunk("no visudo on PATH or in /usr/sbin: install the package sudo")

  defp existing(file), do: if(File.exists?(file), do: file)

  test "on installs the root copy, the unit and each part of the root step, and pins the helper by its sha256",
       %{tmp_dir: tmp} do
    assert {out, 0} = setup_helper(tmp, ["on", "conductor"])
    assert out =~ "installed the unit"

    assert File.read!(helper(tmp)) == File.read!("priv/adapters/shell/session-user-root.sh")
    assert File.read!(command(tmp)) == File.read!("scripts/conductor")
    assert File.read!(tools(tmp)) == "TOOL=podman:/nix/store/0000-podman/bin/podman\n"
    sha = :sha256 |> :crypto.hash(File.read!(helper(tmp))) |> Base.encode16(case: :lower)

    rule = File.read!(rule(tmp))
    assert rule =~ "\nconductor ALL=(root) NOPASSWD: sha256:#{sha} #{helper(tmp)} *\n"
    assert rule =~ "\nconductor ALL=(%dendral-cards) NOPASSWD: ALL\n"

    assert rule =~
             "\nconductor ALL=(root) NOPASSWD: /usr/bin/systemctl reload-or-restart conductor, "

    assert File.stat!(rule(tmp)).mode |> Bitwise.band(0o777) == 0o440

    unit = File.read!(unit(tmp))
    assert unit =~ "\nUser=conductor\n"
    refute unit =~ ~r/^[^#].*@[A-Z_]+@/m
    assert File.read!(Path.join(tmp, "systemd.log")) =~ "daemon-reload\nenable conductor\n"
  end

  test "the root step runs only a root-owned file: the unit names the root copy for each step as root",
       %{tmp_dir: tmp} do
    assert {_out, 0} = setup_helper(tmp, ["on", "conductor"])

    as_root =
      for line <- String.split(File.read!(unit(tmp)), "\n"),
          [_, command] <- [Regex.run(~r/^Exec\w+=\+(\S+)/, line)],
          do: command

    assert as_root == List.duplicate(root_copy(tmp, "setup-session-helper.sh"), 2)
    # The one-time setup installs the root copy with mode 755: only its owner, root, writes it.
    assert File.stat!(root_copy(tmp, "setup-session-helper.sh")).mode |> Bitwise.band(0o777) ==
             0o755
  end

  test "the root step refuses a file that root does not own, and changes nothing", %{tmp_dir: tmp} do
    assert {_out, 0} = setup_helper(tmp, ["on", "conductor"])
    File.rm!(rule(tmp))
    # The test's user owns the root copy here: an owner of another uid stands for root.
    other = File.stat!(root_copy(tmp, "setup-session-helper.sh")).uid + 1

    assert {out, 1} = root_step(tmp, [{"SETUP_HELPER_OWNER", "#{other}"}])
    assert out =~ "is not a root-owned file that only root can write"
    refute File.exists?(rule(tmp))
  end

  test "the root step refuses a file that others can write, and changes nothing", %{tmp_dir: tmp} do
    assert {_out, 0} = setup_helper(tmp, ["on", "conductor"])
    File.rm!(rule(tmp))
    File.chmod!(root_copy(tmp, "setup-session-helper.sh"), 0o777)

    assert {out, 1} = root_step(tmp)
    assert out =~ "is not a root-owned file that only root can write"
    refute File.exists?(rule(tmp))
  end

  test "a root step with a missing sudo rule writes it, and the rule passes visudo -c", %{
    tmp_dir: tmp
  } do
    assert {_out, 0} = setup_helper(tmp, ["on", "conductor"])
    File.rm!(rule(tmp))

    assert {out, 0} = root_step(tmp)
    assert out =~ "root step: wrote #{rule(tmp)}\n"

    assert {_out, 0} = System.cmd(visudo(), ["-cf", rule(tmp)], stderr_to_stdout: true)
  end

  test "the root step states its bound, and writes at most four files and nothing when each part matches",
       %{tmp_dir: tmp} do
    assert File.read!(@script) =~ "# **Bound:** the root step writes at most four files"
    assert {_out, 0} = setup_helper(tmp, ["on", "conductor"])

    assert {"setup-session-helper: root step: each part matches the root copy\n", 0} =
             root_step(tmp)

    Enum.each([helper(tmp), tools(tmp), rule(tmp), command(tmp)], &File.rm!/1)
    assert {out, 0} = root_step(tmp)
    assert out |> String.split("\n") |> Enum.count(&(&1 =~ "root step: wrote")) == 4
  end

  test "on removes the old user unit of the start at boot, so only the unit conductor starts Conductor",
       %{
         tmp_dir: tmp
       } do
    user = Path.join(tmp, "home/conductor/.config/systemd/user")
    File.mkdir_p!(Path.join(user, "default.target.wants"))
    File.write!(Path.join(user, "conductor.service"), "[Service]\nExecStart=make start\n")
    File.ln_s!("../conductor.service", Path.join(user, "default.target.wants/conductor.service"))

    assert {out, 0} = setup_helper(tmp, ["on", "conductor"])
    assert out =~ "removed the old user unit #{user}/conductor.service"
    refute File.exists?(Path.join(user, "conductor.service"))

    assert {:error, :enoent} =
             File.read_link(Path.join(user, "default.target.wants/conductor.service"))
  end

  test "the root step warns when the root copy differs from the copy Blue", %{tmp_dir: tmp} do
    assert {_out, 0} = setup_helper(tmp, ["on", "conductor"])
    blue = Path.join(tmp, "home/conductor/conductor/blue/scripts")
    File.mkdir_p!(blue)
    File.write!(Path.join(blue, "conductor"), "#!/bin/sh\n# a newer master\n")

    assert {out, 0} = root_step(tmp)
    assert out =~ "warning: the root copy of scripts/conductor differs from the copy Blue"
  end

  test "off removes the unit, the command, the rule, the helper and the root copy", %{
    tmp_dir: tmp
  } do
    assert {_out, 0} = setup_helper(tmp, ["on", "conductor"])
    assert {_out, 0} = setup_helper(tmp, ["off"])

    for file <- [unit(tmp), command(tmp), rule(tmp), helper(tmp), tools(tmp), root_copy(tmp, "")],
        do: refute(File.exists?(file))
  end

  test "on refuses a name that is not a Linux user name, and changes nothing", %{tmp_dir: tmp} do
    assert {out, 1} = setup_helper(tmp, ["on", "a b"])
    assert out =~ "is not a Linux user name"
    assert File.ls!(tmp) == []
  end
end
