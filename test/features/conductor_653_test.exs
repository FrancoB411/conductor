defmodule Conductor.Features.Conductor653Test do
  # dendral/conductor#653: Conductor's root setup builds the Podman of Conductor's own flake, keeps it with a
  # garbage-collection root, and pins it for the Engineers. Each scenario runs the real one-time setup
  # (scripts/setup-session-helper.sh on) in its test mode, under a temporary root. The stand-in nix
  # (test/fixtures/shell/nix/nix) builds a stand-in Podman in a temporary store and points the out-link at it, as a real
  # `nix build` does; with FAKE_NIX_FAIL set, its build fails. The stand-in systemctl
  # (test/fixtures/shell/systemd/systemctl) runs the lines of the real unit file with the unit's own PATH, and the
  # stand-in sudo (test/fixtures/shell/sudo) runs its command as the test's user. So no test builds Podman, or changes
  # the systemd, the sudo rules or the users of the machine. The build from a plain root shell
  # on the workstation is the smoke test: the Owner Step of the Card.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-653.feature"

  @user "dendral-session"

  # A folder of its own: the path goes into the unit, which takes no comma of a test name in a path.
  setup do
    tmp = Path.join(System.tmp_dir!(), "conductor-653-#{System.unique_integer([:positive])}")
    File.mkdir_p!(tmp)
    on_exit(fn -> File.rm_rf!(tmp) end)

    root = Path.join(tmp, "root")
    home = Path.join(tmp, "home/#{@user}")
    store = Path.join(tmp, "nix/store")

    # The unit's PATH holds the Nix profile of the Conductor user: the stand-in nix stands there for the real one.
    profile = Path.join(home, ".nix-profile/bin")
    File.mkdir_p!(profile)
    File.ln_s!(Path.expand("test/fixtures/shell/nix/nix"), Path.join(profile, "nix"))

    # A plain root shell: the stand-ins, then the base folders of the system. No folder holds a podman.
    path =
      Enum.join(
        [
          Path.expand("test/fixtures/shell/systemd"),
          Path.expand("test/fixtures/shell/nix"),
          Path.expand("test/fixtures/shell"),
          "/usr/bin",
          "/bin"
        ],
        ":"
      )

    env = %{
      "SETUP_HELPER_TEST" => "1",
      "SETUP_HELPER_ROOT" => root,
      "SETUP_HELPER_HOME" => home,
      "HOME" => home,
      "PODMAN" => nil,
      "PATH" => path,
      "FAKE_NIX_STORE" => store,
      "FAKE_NIX_LOG" => Path.join(tmp, "nix.log"),
      "FAKE_SYSTEMD_UNIT" => Path.join(root, "etc/systemd/system/conductor.service"),
      "FAKE_SYSTEMD_STATE" => Path.join(tmp, "systemd.state"),
      "FAKE_SYSTEMD_LOG" => Path.join(tmp, "systemd.log"),
      "FAKE_SYSTEMD_JOURNAL" => Path.join(tmp, "systemd.journal")
    }

    {:ok, %{tmp: tmp, root: root, store: store, env: env}}
  end

  defp path(%{root: root}, file), do: Path.join(root, file)
  defp root_copy(ctx, file), do: path(ctx, "usr/local/lib/conductor/" <> file)
  defp tools(ctx), do: path(ctx, "opt/dendral-session-helper/session-tools.conf")
  defp rule(ctx), do: path(ctx, "etc/sudoers.d/conductor-card-users")
  defp helper(ctx), do: path(ctx, "opt/dendral-session-helper/session-user-root.sh")
  defp command(ctx), do: path(ctx, "usr/local/bin/conductor")

  defp run(%{env: env}, program, args),
    do: System.cmd(program, args, env: Enum.to_list(env), stderr_to_stdout: true)

  defp setup_on(ctx), do: run(ctx, Path.expand("scripts/setup-session-helper.sh"), ["on", @user])

  defp pinned(ctx) do
    # The pins hold one line for each tool: Podman, and the tmux of conductor#676.
    [_, podman] = Regex.run(~r/^TOOL=podman:(\S+)\n/m, File.read!(tools(ctx)))
    podman
  end

  defp nix_builds(%{env: env}) do
    case File.read(env["FAKE_NIX_LOG"]) do
      {:ok, log} -> log |> String.split("\n") |> Enum.filter(&(&1 =~ " build "))
      {:error, :enoent} -> []
    end
  end

  defp assert_built_from_root_copy(ctx) do
    assert [build | _] = nix_builds(ctx)

    assert build =~
             "build path:#{root_copy(ctx, "flake")}#podman --out-link #{root_copy(ctx, "podman")}"
  end

  # Scenario: The Owner runs the setup from a plain root shell

  defgiven ~r/^a shell with no podman on PATH and no PODMAN variable\z/, _, ctx do
    assert {"", status} = run(ctx, "/bin/sh", ["-c", "command -v podman"])
    assert status != 0
    assert {"", 0} = run(ctx, "/usr/bin/env", ["sh", "-c", "env | grep ^PODMAN= || true"])
    {:ok, %{}}
  end

  defwhen ~r/^the Owner runs scripts\/setup-session-helper\.sh on dendral-session as root\z/,
          _,
          ctx do
    {out, status} = setup_on(ctx)
    {:ok, %{out: out, status: status}}
  end

  defthen ~r/^the root step builds the Podman of Conductor's flake\z/, _, ctx do
    assert ctx.status == 0, ctx.out
    refute ctx.out =~ "warning: no podman"
    assert_built_from_root_copy(ctx)
    # The flake that root builds is the root-owned copy of Conductor's flake.
    assert File.read!(root_copy(ctx, "flake/flake.nix")) == File.read!("flake.nix")
    assert File.read!(root_copy(ctx, "flake/flake.lock")) == File.read!("flake.lock")
    {:ok, %{}}
  end

  defthen ~r/^it keeps a garbage-collection root for it under \/usr\/local\/lib\/conductor\z/,
          _,
          ctx do
    # nix build --out-link makes the link a garbage-collection root of the store path it points at.
    assert {:ok, target} = File.read_link(root_copy(ctx, "podman"))
    assert String.starts_with?(target, ctx.store)
    {:ok, %{target: target}}
  end

  defthen ~r/^it writes session-tools\.conf with that Podman's \/nix\/store path\z/, _, ctx do
    assert pinned(ctx) == Path.join(ctx.target, "bin/podman")
    assert File.read!(root_copy(ctx, "session-tools.conf")) == File.read!(tools(ctx))
    {:ok, %{}}
  end

  # Scenario: The build of Podman fails

  defgiven ~r/^the root step cannot build the Podman of Conductor's flake\z/, _, ctx do
    {:ok, %{env: Map.put(ctx.env, "FAKE_NIX_FAIL", "1")}}
  end

  defwhen ~r/^the Owner runs the setup\z/, _, ctx do
    {out, status} = setup_on(ctx)
    {:ok, %{out: out, status: status}}
  end

  defthen ~r/^the setup stops with an error that names the failed build\z/, _, ctx do
    assert ctx.status == 1
    assert ctx.out =~ "the build of the Podman of Conductor's flake failed"
    assert ctx.out =~ "#{root_copy(ctx, "flake")}#podman"
    {:ok, %{}}
  end

  defthen ~r/^it writes no sudo rule, no helper and no command\z/, _, ctx do
    for file <- [rule(ctx), helper(ctx), command(ctx), tools(ctx)], do: refute(File.exists?(file))
    {:ok, %{}}
  end

  # Scenario: The pinned Podman is gone at a start

  defgiven ~r/^session-tools\.conf names a Podman path that no longer exists\z/, _, ctx do
    assert {_out, 0} = setup_on(ctx)
    gone = pinned(ctx)
    # A nix-collect-garbage deletes the store path, and the pin still names it.
    File.rm_rf!(ctx.store)
    refute File.exists?(gone)
    File.write!(ctx.env["FAKE_NIX_LOG"], "")
    File.write!(ctx.env["FAKE_SYSTEMD_JOURNAL"], "")
    {:ok, %{gone: gone}}
  end

  # The stand-in systemctl runs the installed unit, with its start (ExecStart) as `true`: the start of Conductor is not
  # of this Card, and a test starts no Conductor of the repo.
  defwhen ~r/^systemd runs the repair step at a start of the unit conductor\z/, _, ctx do
    unit = Path.join(ctx.tmp, "conductor.service")

    File.write!(
      unit,
      String.replace(
        File.read!(ctx.env["FAKE_SYSTEMD_UNIT"]),
        ~r/^ExecStart=.*/m,
        "ExecStart=true"
      )
    )

    ctx = %{ctx | env: Map.put(ctx.env, "FAKE_SYSTEMD_UNIT", unit)}

    {out, status} =
      run(ctx, Path.expand("test/fixtures/shell/systemd/systemctl"), ["start", "conductor"])

    {:ok,
     %{
       env: ctx.env,
       out: out,
       status: status,
       journal: File.read!(ctx.env["FAKE_SYSTEMD_JOURNAL"])
     }}
  end

  defthen ~r/^the repair step builds the Podman of the root-owned copy again\z/, _, ctx do
    assert ctx.journal =~ "root step: the pinned Podman #{ctx.gone} is gone"
    assert_built_from_root_copy(ctx)
    {:ok, %{}}
  end

  defthen ~r/^it pins the new \/nix\/store path in session-tools\.conf\z/, _, ctx do
    podman = pinned(ctx)
    assert File.exists?(podman)
    assert {:ok, target} = File.read_link(root_copy(ctx, "podman"))
    assert podman == Path.join(target, "bin/podman")
    assert File.read!(root_copy(ctx, "session-tools.conf")) == File.read!(tools(ctx))
    {:ok, %{}}
  end

  # Scenario: The repair step cannot build the missing Podman

  defthen ~r/^the start of the unit fails\z/, _, ctx do
    assert ctx.status == 1
    assert File.read!(ctx.env["FAKE_SYSTEMD_STATE"]) == "failed\n"
    {:ok, %{}}
  end

  defthen ~r/^conductor status shows the error that names the failed build\z/, _, ctx do
    assert {out, 0} = run(ctx, command(ctx), ["status"])
    assert out =~ "Active: failed"
    assert out =~ "the build of the Podman of Conductor's flake failed"
    {:ok, %{}}
  end
end
