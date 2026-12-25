defmodule Conductor.Features.Conductor755Test do
  # dendral/conductor#755: the root step compares the root copy with the newest of Blue and Green. Each scenario runs
  # the real setup (scripts/setup-session-helper.sh) in its test mode, under a temporary root. The two copies are folders of
  # the temporary home with the files that the root step reads, and a smoke file as a Deploy writes it. The stand-in
  # systemctl (test/fixtures/shell/systemd/systemctl) runs the root step of the real unit file.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-755.feature"

  @user "conductor"
  @systemctl Path.expand("test/fixtures/shell/systemd/systemctl")

  # The files of a copy that the root step compares.
  @files ~w(scripts/setup-session-helper.sh priv/adapters/shell/session-user-root.sh scripts/conductor
            priv/systemd/conductor.service priv/systemd/conductor-metrics.service priv/systemd/conductor-metrics.yml
            priv/systemd/conductor-node-exporter.service flake.nix flake.lock)

  # A folder of its own: the path goes into the unit, which takes no comma of a test name in a path.
  setup do
    tmp = Path.join(System.tmp_dir!(), "conductor-755-#{System.unique_integer([:positive])}")
    bin = Path.join(tmp, "bin")
    File.mkdir_p!(bin)
    on_exit(fn -> File.rm_rf!(tmp) end)

    # This machine has a Tailscale address, so the setup has no reason of its own to warn.
    File.write!(Path.join(bin, "tailscale"), "#!/bin/sh\necho 100.64.0.7\n")
    File.chmod!(Path.join(bin, "tailscale"), 0o755)

    root = Path.join(tmp, "root")
    home = Path.join(tmp, "home")

    path =
      [bin, Path.dirname(@systemctl), Path.expand("test/fixtures/shell/nix")]
      |> Enum.concat([System.get_env("PATH")])
      |> Enum.join(":")

    env = %{
      "SETUP_HELPER_TEST" => "1",
      "SETUP_HELPER_ROOT" => root,
      "SETUP_HELPER_HOME" => home,
      "PATH" => path,
      "FAKE_NIX_STORE" => Path.join(tmp, "nix/store"),
      "FAKE_NIX_LOG" => Path.join(tmp, "nix.log"),
      "FAKE_SYSTEMD_UNIT" => Path.join(root, "etc/systemd/system/conductor.service"),
      "FAKE_SYSTEMD_STATE" => Path.join(tmp, "systemd.state"),
      "FAKE_SYSTEMD_LOG" => Path.join(tmp, "systemd.log"),
      "FAKE_SYSTEMD_JOURNAL" => Path.join(tmp, "systemd.journal")
    }

    {:ok, %{tmp: tmp, conductor: Path.join(home, "conductor"), env: env}}
  end

  # The copy `copy`, which passed its smoke test `age` seconds ago. It holds the files of this repo, and one more line
  # in each file of `changed`.
  defp copy(ctx, copy, age, changed) do
    for file <- @files do
      target = Path.join([ctx.conductor, copy, file])
      File.mkdir_p!(Path.dirname(target))
      more = if file in changed, do: "# another merge\n", else: ""
      File.write!(target, File.read!(file) <> more)
    end

    smoke = Path.join(ctx.conductor, "smoke-#{copy}")
    File.write!(smoke, "3f2a9c1\nok\n")
    File.touch!(smoke, System.os_time(:second) - age)
  end

  defp run(env, program, args),
    do: System.cmd(program, args, env: Enum.to_list(env), stderr_to_stdout: true)

  defp setup_on(env), do: run(env, Path.expand("scripts/setup-session-helper.sh"), ["on", @user])

  # Scenarios: Green is newer than Blue, and Blue is newer than Green

  defgiven ~r/^(?<new>Blue|Green) holds the newest master and (?<old>Blue|Green) holds the merge before it\z/,
           %{new: new, old: old},
           ctx do
    copy(ctx, String.downcase(old), 600, ["scripts/conductor", "flake.lock"])
    copy(ctx, String.downcase(new), 60, [])
    :ok
  end

  defwhen ~r/^the Owner runs the setup from the newest master\z/, _, ctx do
    assert {out, 0} = setup_on(ctx.env)
    {:ok, %{out: out}}
  end

  defthen ~r/^the setup prints no warning\z/, _, ctx do
    assert ctx.out =~ "installed the unit"
    refute ctx.out =~ "warning"
    :ok
  end

  # Scenario: The root copy is old

  defgiven ~r/^both copies hold a newer command than the root copy\z/, _, ctx do
    assert {_out, 0} = setup_on(ctx.env)
    copy(ctx, "blue", 600, ["scripts/conductor"])
    copy(ctx, "green", 60, ["scripts/conductor", "flake.lock"])
    :ok
  end

  # The start itself (ExecStart) is `true`: a test starts no Conductor of the repo.
  defwhen ~r/^the root step runs at a start of Conductor\z/, _, ctx do
    installed = File.read!(ctx.env["FAKE_SYSTEMD_UNIT"])
    unit = Path.join(ctx.tmp, "conductor.service")
    File.write!(unit, String.replace(installed, ~r/^ExecStart=.*/m, "ExecStart=true"))

    assert {_out, 0} =
             run(%{ctx.env | "FAKE_SYSTEMD_UNIT" => unit}, @systemctl, ["start", "conductor"])

    {:ok, %{out: File.read!(ctx.env["FAKE_SYSTEMD_JOURNAL"])}}
  end

  defthen ~r/^the setup names each file that differs, the copy that it read, and the command to run\z/,
          _,
          ctx do
    warnings = ctx.out |> String.split("\n") |> Enum.filter(&(&1 =~ "warning"))

    assert warnings ==
             for(
               file <- ["scripts/conductor", "flake.lock"],
               do:
                 "setup-session-helper: warning: the root copy of #{file} differs from the copy Green, the newest " <>
                   "copy. Run sudo scripts/setup-session-helper.sh on #{@user} in the conductor repo."
             )

    :ok
  end
end
