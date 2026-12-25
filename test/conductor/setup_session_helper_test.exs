defmodule Conductor.SetupSessionHelperTest do
  @moduledoc """
  The root setup of Conductor (scripts/setup-session-helper.sh, conductor#107, conductor#622). The one-time setup
  (`on`) installs the root copy, the unit conductor, and runs the root step (`repair`). The root step installs the
  helper, the tool pins, a sudo rule that pins the helper by its sha256, and the command `conductor`. The tool pins
  name the Podman and the tmux that the root step builds from the root-owned copy of Conductor's flake (conductor#653,
  conductor#676). `conductor attach` runs that tmux. `on` also installs and starts the two units of the machine metrics,
  which run the VictoriaMetrics and the node_exporter of the same flake (conductor#668).

  It keeps the rule "The root step runs only a root-owned file" (conductor#622): the unit runs the root step only from
  the root copy, and the root step refuses to run, or to build a flake, from a file that root does not own or that
  others can write. It also
  checks that the script states the bound of the root step: four files and one group (guides/architecture/capacity.md).

  It keeps the rule "The setup compares the root copy with the newest copy" (conductor#755): of Blue and Green, the copy
  with the newest smoke file that says "ok".

  The test runs the script in its test mode, which needs no root and writes under a temporary folder, with the stand-in
  systemctl (test/fixtures/shell/systemd/systemctl) and the stand-in nix (test/fixtures/shell/nix/nix) first on PATH. The
  stand-in nix builds a stand-in of each tool in the folder FAKE_NIX_STORE, and fails its build with FAKE_NIX_FAIL. The
  stand-in tailscale of the test gives no address, unless the test sets one.
  """

  use ExUnit.Case, async: true

  @script Path.expand("scripts/setup-session-helper.sh")

  # A folder of its own: the path goes into the unit, which takes no comma of a test name in a path.
  setup do
    tmp =
      Path.join(System.tmp_dir!(), "setup-session-helper-#{System.unique_integer([:positive])}")

    File.mkdir_p!(tmp)
    on_exit(fn -> File.rm_rf!(tmp) end)

    # Outside `tmp`, so a test can see that the setup writes nothing there.
    stand_ins = tmp <> "-bin"
    File.mkdir_p!(stand_ins)
    on_exit(fn -> File.rm_rf!(stand_ins) end)

    File.write!(
      Path.join(stand_ins, "tailscale"),
      "#!/bin/sh\n[ -n \"$FAKE_TAILSCALE_IP\" ] && echo \"$FAKE_TAILSCALE_IP\"\n"
    )

    File.chmod!(Path.join(stand_ins, "tailscale"), 0o755)
    %{tmp_dir: tmp}
  end

  defp env(tmp, extra) do
    [
      {"SETUP_HELPER_TEST", "1"},
      {"SETUP_HELPER_ROOT", tmp},
      {"SETUP_HELPER_HOME", Path.join(tmp, "home/conductor")},
      {"PODMAN", nil},
      {"FAKE_NIX_STORE", store(tmp)},
      {"FAKE_NIX_LOG", Path.join(tmp, "nix.log")},
      {"PATH",
       Enum.join(
         [
           tmp <> "-bin",
           Path.expand("test/fixtures/shell/systemd"),
           Path.expand("test/fixtures/shell/nix"),
           System.get_env("PATH")
         ],
         ":"
       )},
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

  defp unit(tmp, name \\ "conductor"),
    do: Path.join(tmp, "etc/systemd/system/#{name}.service")

  defp store(tmp), do: Path.join(tmp, "nix/store")

  defp podman(tmp),
    do: Path.join(store(tmp), "00000000000000000000000000000000-podman/bin/podman")

  defp tmux(tmp), do: Path.join(store(tmp), "00000000000000000000000000000000-tmux/bin/tmux")

  defp victoriametrics(tmp),
    do:
      Path.join(
        store(tmp),
        "00000000000000000000000000000000-victoriametrics/bin/victoria-metrics"
      )

  defp node_exporter(tmp),
    do: Path.join(store(tmp), "00000000000000000000000000000000-node-exporter/bin/node_exporter")

  defp pins(tmp),
    do: """
    TOOL=podman:#{podman(tmp)}
    TOOL=tmux:#{tmux(tmp)}
    TOOL=victoriametrics:#{victoriametrics(tmp)}
    TOOL=node-exporter:#{node_exporter(tmp)}
    """

  # visudo of the machine. A missing visudo gives no verdict, so the test fails: the stage ci of the Dockerfile installs
  # the package sudo, which holds it.
  defp visudo,
    do:
      System.find_executable("visudo") || existing("/usr/sbin/visudo") ||
        flunk("no visudo on PATH or in /usr/sbin: install the package sudo")

  defp existing(file), do: if(File.exists?(file), do: file)

  # The PATH of the test with the stand-in systemctl and no nix. A folder of PATH that holds a nix gives way to a
  # folder of links to each of its other programs, so the script keeps bash and the core tools.
  defp path_without_nix(tmp) do
    links = Path.join(tmp, "bin-without-nix")
    File.mkdir_p!(links)

    dirs =
      for dir <- String.split(System.get_env("PATH"), ":"),
          dir != "",
          do: if(File.exists?(Path.join(dir, "nix")), do: link_all_but_nix(dir, links), else: dir)

    Enum.join([Path.expand("test/fixtures/shell/systemd") | Enum.uniq(dirs)], ":")
  end

  defp link_all_but_nix(dir, links) do
    for program <- File.ls!(dir),
        program != "nix",
        not File.exists?(Path.join(links, program)),
        do: File.ln_s!(Path.join(dir, program), Path.join(links, program))

    links
  end

  test "on installs the root copy, the unit and each part of the root step, and pins the helper by its sha256",
       %{tmp_dir: tmp} do
    assert {out, 0} = setup_helper(tmp, ["on", "conductor"])
    assert out =~ "installed the unit"

    assert File.read!(helper(tmp)) == File.read!("priv/adapters/shell/session-user-root.sh")
    assert File.read!(command(tmp)) == File.read!("scripts/conductor")
    assert File.read!(tools(tmp)) == pins(tmp)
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

  test "on builds VictoriaMetrics and node_exporter with an out-link each, and installs both units",
       %{tmp_dir: tmp} do
    assert {out, 0} = setup_helper(tmp, ["on", "conductor"])
    assert out =~ "started the units of the machine metrics"

    for {name, program} <- [
          {"victoriametrics", victoriametrics(tmp)},
          {"node-exporter", node_exporter(tmp)}
        ],
        do:
          assert(
            File.read_link(root_copy(tmp, name)) == {:ok, Path.dirname(Path.dirname(program))}
          )

    for name <- ["conductor-metrics", "conductor-node-exporter"] do
      unit = File.read!(unit(tmp, name))
      refute unit =~ ~r/^[^#].*@[A-Z_]+@/m
      assert File.stat!(unit(tmp, name)).mode |> Bitwise.band(0o777) == 0o644
    end
  end

  test "the units of the machine metrics run only programs and a config of the root copy, and not as root",
       %{tmp_dir: tmp} do
    assert {_out, 0} = setup_helper(tmp, ["on", "conductor"])
    copy = root_copy(tmp, "")

    for {name, program} <- [
          {"conductor-metrics", victoriametrics(tmp)},
          {"conductor-node-exporter", node_exporter(tmp)}
        ] do
      unit = File.read!(unit(tmp, name))
      assert [[_, command]] = Regex.scan(~r/^Exec\w+=(\S+)/m, unit)
      # The out-link of the root copy leads to the program that the root step built.
      assert String.starts_with?(command, copy)
      assert File.read!(command) == File.read!(program)
      assert unit =~ "\nDynamicUser=yes\n"
      refute unit =~ ~r/^User=/m
    end

    assert File.read!(unit(tmp, "conductor-metrics")) =~
             " -promscrape.config=#{root_copy(tmp, "conductor-metrics.yml")} "
  end

  test "on stops when the build of VictoriaMetrics fails, and installs no unit", %{tmp_dir: tmp} do
    assert {out, 1} =
             setup_helper(tmp, ["on", "conductor"], [{"FAKE_NIX_FAIL", "victoriametrics"}])

    assert out =~ "the build of the VictoriaMetrics of Conductor's flake failed"
    assert File.ls!(Path.join(tmp, "etc/systemd/system")) == []
    refute File.exists?(tools(tmp))
  end

  test "VictoriaMetrics listens on the Tailscale address too, and on localhost only without one",
       %{tmp_dir: tmp} do
    assert {out, 0} =
             setup_helper(tmp, ["on", "conductor"], [{"FAKE_TAILSCALE_IP", "100.64.0.7"}])

    refute out =~ "no Tailscale address"

    assert File.read!(unit(tmp, "conductor-metrics")) =~
             " -httpListenAddr=127.0.0.1:8428,100.64.0.7:8428 "

    assert {out, 0} = setup_helper(tmp, ["on", "conductor"])
    assert out =~ "warning: this machine has no Tailscale address"
    assert File.read!(unit(tmp, "conductor-metrics")) =~ " -httpListenAddr=127.0.0.1:8428 "
  end

  test "VictoriaMetrics listens on localhost only when tailscale prints a text that is no IPv4 address",
       %{tmp_dir: tmp} do
    assert {out, 0} =
             setup_helper(tmp, ["on", "conductor"], [{"FAKE_TAILSCALE_IP", "Logged out."}])

    assert out =~ "warning: this machine has no Tailscale address"
    assert File.read!(unit(tmp, "conductor-metrics")) =~ " -httpListenAddr=127.0.0.1:8428 "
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

  test "the root step refuses a flake that others can write, and builds nothing", %{tmp_dir: tmp} do
    assert {_out, 0} = setup_helper(tmp, ["on", "conductor"])
    File.rm_rf!(store(tmp))
    File.write!(Path.join(tmp, "nix.log"), "")
    File.chmod!(root_copy(tmp, "flake/flake.nix"), 0o666)

    assert {out, 1} = root_step(tmp)

    assert out =~
             "#{root_copy(tmp, "flake/flake.nix")} is not a root-owned file that only root can write"

    assert File.read!(Path.join(tmp, "nix.log")) == ""
  end

  test "on builds the Podman of the root-owned copy of the flake, keeps it with an out-link and pins it",
       %{tmp_dir: tmp} do
    assert {_out, 0} = setup_helper(tmp, ["on", "conductor"])

    assert File.read!(Path.join(tmp, "nix.log")) =~
             "build path:#{root_copy(tmp, "flake")}#podman --out-link #{root_copy(tmp, "podman")}\n"

    assert File.read!(root_copy(tmp, "flake/flake.nix")) == File.read!("flake.nix")
    assert File.read!(root_copy(tmp, "flake/flake.lock")) == File.read!("flake.lock")

    assert File.read_link(root_copy(tmp, "podman")) ==
             {:ok, Path.dirname(Path.dirname(podman(tmp)))}

    assert File.read!(root_copy(tmp, "session-tools.conf")) == pins(tmp)
  end

  test "on builds the tmux of the root-owned copy of the flake, keeps it with an out-link and pins it",
       %{tmp_dir: tmp} do
    assert {out, 0} = setup_helper(tmp, ["on", "conductor"])
    assert out =~ "pinned the tmux of Conductor's flake: #{tmux(tmp)}"

    assert File.read!(Path.join(tmp, "nix.log")) =~
             "build path:#{root_copy(tmp, "flake")}#tmux --out-link #{root_copy(tmp, "tmux")}\n"

    assert File.read_link(root_copy(tmp, "tmux")) == {:ok, Path.dirname(Path.dirname(tmux(tmp)))}
    assert File.read!(tools(tmp)) =~ ~r/^TOOL=tmux:#{Regex.escape(tmux(tmp))}$/m
  end

  test "the root step builds a pinned tmux that is gone again, and pins it", %{tmp_dir: tmp} do
    assert {_out, 0} = setup_helper(tmp, ["on", "conductor"])
    File.rm_rf!(Path.dirname(Path.dirname(tmux(tmp))))

    assert {out, 0} = root_step(tmp)
    assert out =~ "root step: the pinned tmux #{tmux(tmp)} is gone: building it again"
    assert File.exists?(tmux(tmp))
    assert File.read!(tools(tmp)) == pins(tmp)
  end

  test "conductor attach runs the pinned tmux as the Conductor user, not the tmux of PATH", %{
    tmp_dir: tmp
  } do
    assert {_out, 0} = setup_helper(tmp, ["on", "conductor"])
    sessions = Path.join(tmp, "tmux.sessions")
    File.write!(sessions, "tech-lead\n")

    # The PATH holds the stand-in sudo, and a tmux of another version that fails each call.
    bin = Path.join(tmp, "bin")
    File.mkdir_p!(bin)
    File.ln_s!(Path.expand("test/fixtures/shell/sudo"), Path.join(bin, "sudo"))

    File.write!(
      Path.join(bin, "tmux"),
      "#!/bin/sh\necho 'server exited unexpectedly' >&2\nexit 1\n"
    )

    File.chmod!(Path.join(bin, "tmux"), 0o755)
    {"PATH", path} = List.keyfind(env(tmp, []), "PATH", 0)

    attach_env = [
      {"CONDUCTOR_TOOLS_CONF", tools(tmp)},
      {"FAKE_TMUX_SESSIONS", sessions},
      {"FAKE_TMUX_LOG", Path.join(tmp, "tmux.log")},
      {"PATH", bin <> ":" <> path}
    ]

    assert {_out, 0} =
             System.cmd(command(tmp), ["attach", "tech-lead"],
               env: env(tmp, attach_env),
               stderr_to_stdout: true
             )

    assert File.read!(Path.join(tmp, "tmux.log")) ==
             "has-session -t =tech-lead\nattach -t tech-lead\n"
  end

  test "conductor attach names the root step when no tmux is pinned", %{tmp_dir: tmp} do
    assert {out, 1} =
             System.cmd(Path.expand("scripts/conductor"), ["attach"],
               env: [{"CONDUCTOR_TOOLS_CONF", tools(tmp)}],
               stderr_to_stdout: true
             )

    assert out =~ "no pinned tmux in #{tools(tmp)}"
    assert out =~ "setup-session-helper.sh on"
  end

  test "on stops when the build of Podman fails, and writes no unit, sudo rule, helper or command",
       %{tmp_dir: tmp} do
    assert {out, 1} = setup_helper(tmp, ["on", "conductor"], [{"FAKE_NIX_FAIL", "1"}])
    assert out =~ "the build of the Podman of Conductor's flake failed"
    refute out =~ "warning"

    for file <- [unit(tmp), rule(tmp), helper(tmp), command(tmp), tools(tmp)],
        do: refute(File.exists?(file))
  end

  test "the root step builds a pinned Podman that is gone again, and pins it", %{tmp_dir: tmp} do
    assert {_out, 0} = setup_helper(tmp, ["on", "conductor"])
    File.rm_rf!(store(tmp))

    assert {out, 0} = root_step(tmp)
    assert out =~ "root step: the pinned Podman #{podman(tmp)} is gone: building it again"
    assert File.exists?(podman(tmp))
    assert File.read!(tools(tmp)) == pins(tmp)
  end

  test "the root step stops when it cannot build a pinned Podman that is gone", %{tmp_dir: tmp} do
    assert {_out, 0} = setup_helper(tmp, ["on", "conductor"])
    File.rm_rf!(store(tmp))
    File.rm!(rule(tmp))

    assert {out, 1} = root_step(tmp, [{"FAKE_NIX_FAIL", "1"}])
    assert out =~ "the build of the Podman of Conductor's flake failed"
    refute File.exists?(rule(tmp))
  end

  test "on stops with the error \"no nix\" when no nix is on PATH, and writes no sudo rule",
       %{tmp_dir: tmp} do
    assert {out, 1} = setup_helper(tmp, ["on", "conductor"], [{"PATH", path_without_nix(tmp)}])
    assert out =~ "no nix on PATH"
    refute File.exists?(rule(tmp))
  end

  test "the root step stops with the error \"no nix\" when a pinned Podman is gone and no nix is on PATH",
       %{tmp_dir: tmp} do
    assert {_out, 0} = setup_helper(tmp, ["on", "conductor"])
    File.rm_rf!(store(tmp))
    File.rm!(rule(tmp))

    assert {out, 1} = root_step(tmp, [{"PATH", path_without_nix(tmp)}])
    assert out =~ "no nix on PATH"
    refute File.exists?(rule(tmp))
  end

  test "flake.nix gives each tool that the root step builds" do
    [_, packages] =
      Regex.run(~r/^\s*packages\.\x24\{system\} = \{(.*?)^\s*\};/ms, File.read!("flake.nix"))

    assert packages =~ ~r/^\s*podman = pkgs\.podman;/m
    assert packages =~ ~r/^\s*tmux = pkgs\.tmux;/m
    assert packages =~ ~r/^\s*victoriametrics = pkgs\.victoriametrics;/m
    assert packages =~ ~r/^\s*node-exporter = pkgs\.prometheus-node-exporter;/m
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

  # The copy `name` with another command than the root copy, and its smoke file: `result`, written `age` seconds ago.
  defp other_copy(tmp, name, result, age) do
    conductor = Path.join(tmp, "home/conductor/conductor")
    File.mkdir_p!(Path.join(conductor, "#{name}/scripts"))
    File.write!(Path.join(conductor, "#{name}/scripts/conductor"), "#!/bin/sh\n# #{name}\n")

    if result do
      smoke = Path.join(conductor, "smoke-#{name}")
      File.write!(smoke, "3f2a9c1\n#{result}\n")
      File.touch!(smoke, System.os_time(:second) - age)
    end
  end

  test "the setup compares the root copy with the newest copy: the newest smoke file that says ok",
       %{tmp_dir: tmp} do
    assert {_out, 0} = setup_helper(tmp, ["on", "conductor"])
    warning = "warning: the root copy of scripts/conductor differs from the copy "

    other_copy(tmp, "blue", "ok", 600)
    other_copy(tmp, "green", "ok", 60)
    assert {out, 0} = root_step(tmp)
    assert out =~ warning <> "Green"
    refute out =~ warning <> "Blue"

    other_copy(tmp, "blue", "ok", 30)
    assert {out, 0} = root_step(tmp)
    assert out =~ warning <> "Blue"
    refute out =~ warning <> "Green"

    # Both smoke files have the same time: the root step reads one copy, Blue, and never both.
    same = System.os_time(:second) - 20

    for name <- ~w(blue green),
        do: File.touch!(Path.join(tmp, "home/conductor/conductor/smoke-#{name}"), same)

    assert {out, 0} = root_step(tmp)
    assert out =~ warning <> "Blue"
    refute out =~ warning <> "Green"

    # Blue failed its newest smoke test, so it never worked: Green is the newest copy that did.
    other_copy(tmp, "blue", "error: its web page: the page answered HTTP 500", 10)
    assert {out, 0} = root_step(tmp)
    assert out =~ warning <> "Green"
    refute out =~ warning <> "Blue"
  end

  test "the root step prints no warning and ends well when no copy has a smoke file, as at the first start",
       %{tmp_dir: tmp} do
    assert {_out, 0} = setup_helper(tmp, ["on", "conductor"])
    other_copy(tmp, "blue", nil, 0)

    assert {"setup-session-helper: root step: each part matches the root copy\n", 0} =
             root_step(tmp)
  end

  test "off removes the units, the command, the rule, the helper and the root copy", %{
    tmp_dir: tmp
  } do
    assert {_out, 0} = setup_helper(tmp, ["on", "conductor"])
    assert {_out, 0} = setup_helper(tmp, ["off"])

    for file <- [command(tmp), rule(tmp), helper(tmp), tools(tmp), root_copy(tmp, "")],
        do: refute(File.exists?(file))

    assert File.ls!(Path.join(tmp, "etc/systemd/system")) == []

    assert File.read!(Path.join(tmp, "systemd.log")) =~
             "disable --now conductor-node-exporter\ndisable --now conductor-metrics\n"
  end

  test "on refuses a name that is not a Linux user name, and changes nothing", %{tmp_dir: tmp} do
    assert {out, 1} = setup_helper(tmp, ["on", "a b"])
    assert out =~ "is not a Linux user name"
    assert File.ls!(tmp) == []
  end
end
