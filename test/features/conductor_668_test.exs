defmodule Conductor.Features.Conductor668Test do
  # conductor#668: Conductor's root setup runs VictoriaMetrics and node_exporter of Conductor's own flake. Each
  # scenario runs the real one-time setup (scripts/setup-session-helper.sh on) in its test mode, under a temporary root,
  # with the stand-in nix and systemctl of test/fixtures/shell and a stand-in tailscale that gives one address. So no
  # test downloads VictoriaMetrics or changes the systemd of the machine. CI holds no VictoriaMetrics: the scenarios of
  # the store check what the installed unit and its scrape config tell VictoriaMetrics to do. The real queries on
  # the workstation are the smoke test, after the Owner Step of the Card.
  # A step pattern reads the names of a machine, a user and a Card as values, so this file names no team.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-668.feature"

  @address "100.64.0.7"

  # A folder of its own: the path goes into the unit, which takes no comma of a test name in a path.
  setup do
    tmp = Path.join(System.tmp_dir!(), "conductor-668-#{System.unique_integer([:positive])}")
    bin = Path.join(tmp, "bin")
    File.mkdir_p!(bin)
    on_exit(fn -> File.rm_rf!(tmp) end)
    File.write!(Path.join(bin, "tailscale"), "#!/bin/sh\necho #{@address}\n")
    File.chmod!(Path.join(bin, "tailscale"), 0o755)

    root = Path.join(tmp, "root")
    fixtures = Path.expand("test/fixtures/shell")
    path = Enum.join([bin, fixtures <> "/systemd", fixtures <> "/nix", "/usr/bin", "/bin"], ":")

    env = [
      {"SETUP_HELPER_TEST", "1"},
      {"SETUP_HELPER_ROOT", root},
      {"SETUP_HELPER_HOME", Path.join(tmp, "home")},
      {"PATH", path},
      {"FAKE_NIX_STORE", Path.join(tmp, "nix/store")},
      {"FAKE_NIX_LOG", Path.join(tmp, "nix.log")},
      {"FAKE_SYSTEMD_UNIT", Path.join(root, "etc/systemd/system/conductor.service")},
      {"FAKE_SYSTEMD_STATE", Path.join(tmp, "systemd.state")},
      {"FAKE_SYSTEMD_LOG", Path.join(tmp, "systemd.log")}
    ]

    {:ok, %{tmp: tmp, root: root, env: env}}
  end

  defp setup_on(ctx, user \\ "conductor") do
    {out, status} =
      System.cmd(Path.expand("scripts/setup-session-helper.sh"), ["on", user],
        env: ctx.env,
        stderr_to_stdout: true
      )

    assert status == 0, out
  end

  defp root_copy(ctx, file), do: Path.join([ctx.root, "usr/local/lib/conductor", file])

  defp unit(ctx, name),
    do: File.read!(Path.join([ctx.root, "etc/systemd/system", name <> ".service"]))

  # The values of a setting of a unit file, each split at its spaces.
  defp values(unit, setting) do
    for "" <> line <- String.split(unit, "\n"),
        String.starts_with?(line, setting <> "="),
        value <- line |> String.replace_prefix(setting <> "=", "") |> String.split(" "),
        do: value
  end

  # The one job of the installed scrape config.
  defp scrape(ctx) do
    config = root_copy(ctx, "conductor-metrics.yml")
    assert "-promscrape.config=#{config}" in values(unit(ctx, "conductor-metrics"), "ExecStart")
    %{"scrape_configs" => [job]} = YamlElixir.read_from_file!(config)
    job
  end

  # Scenario: The Owner runs the one-time setup

  defgiven ~r/^Conductor's flake gives VictoriaMetrics and node_exporter\z/, _, _ctx do
    flake = File.read!("flake.nix")
    assert flake =~ "victoriametrics = pkgs.victoriametrics;"
    assert flake =~ "node-exporter = pkgs.prometheus-node-exporter;"
    {:ok, %{}}
  end

  defwhen ~r/^the Owner runs scripts\/setup-session-helper\.sh on (?<user>\S+) as root\z/,
          %{user: user},
          ctx do
    setup_on(ctx, user)
    {:ok, %{}}
  end

  defthen ~r/^the root step builds both from the flake with a garbage-collection root, as it does for Podman\z/,
          _,
          ctx do
    log = File.read!(Path.join(ctx.tmp, "nix.log"))

    for tool <- ["podman", "victoriametrics", "node-exporter"] do
      assert log =~
               "build path:#{root_copy(ctx, "flake")}##{tool} --out-link #{root_copy(ctx, tool)}\n"

      assert {:ok, _store_path} = File.read_link(root_copy(ctx, tool))
    end

    {:ok, %{}}
  end

  defthen ~r/^it installs and starts the units conductor-metrics and conductor-node-exporter\z/,
          _,
          ctx do
    log = File.read!(Path.join(ctx.tmp, "systemd.log"))

    for name <- ["conductor-metrics", "conductor-node-exporter"] do
      # The unit runs the program that the root step built.
      [program | _] = values(unit(ctx, name), "ExecStart")
      assert File.exists?(program)
      assert log =~ "enable #{name}\nrestart #{name}\n"
    end

    {:ok, %{}}
  end

  # Scenario: The store keeps 30 days

  defgiven ~r/^VictoriaMetrics runs with a retention of 30 days\z/, _, ctx do
    setup_on(ctx)
    assert "-retentionPeriod=30d" in values(unit(ctx, "conductor-metrics"), "ExecStart")
    {:ok, %{}}
  end

  defwhen ~r/^node_exporter has run for one hour\z/, _, ctx do
    ["--web.listen-address=" <> address] =
      for "--web.listen" <> _ = flag <-
            values(unit(ctx, "conductor-node-exporter"), "ExecStart"),
          do: flag

    {:ok, %{address: address}}
  end

  defthen ~r/^a query of node_memory_MemAvailable_bytes for \S+ gives a value for each minute of that hour\z/,
          _,
          ctx do
    # VictoriaMetrics reads node_exporter each minute, and labels its samples with the host name of the machine.
    assert %{"scrape_interval" => "60s", "static_configs" => [target]} = scrape(ctx)
    assert target == %{"targets" => [ctx.address], "labels" => %{"host" => "%{HOST}"}}
    assert "HOST=%H" in values(unit(ctx, "conductor-metrics"), "Environment")
    {:ok, %{}}
  end

  # Scenario: The server pushes its metrics

  defgiven(
    ~r/^the server's agent of card \S+ sends to port 8428 over Tailscale\z/,
    _,
    _ctx,
    do: {:ok, %{target: "#{@address}:8428"}}
  )

  defwhen ~r/^VictoriaMetrics receives the samples\z/, _, ctx do
    setup_on(ctx)

    ["-httpListenAddr=" <> addresses] =
      for "-httpListenAddr" <> _ = flag <- values(unit(ctx, "conductor-metrics"), "ExecStart"),
          do: flag

    assert String.split(addresses, ",") == ["127.0.0.1:8428", ctx.target]
    {:ok, %{}}
  end

  defthen ~r/^a query with the label host="[^"]+" gives the server's memory\z/, _, ctx do
    # VictoriaMetrics keeps the labels that the agent sends: the unit gives no flag that adds or changes a label, and
    # only the job of this machine sets `host`.
    flags = values(unit(ctx, "conductor-metrics"), "ExecStart")
    refute Enum.any?(flags, &(&1 =~ ~r/relabel|extraLabel/i))
    assert scrape(ctx)["job_name"] == "node"
    {:ok, %{}}
  end

  # Scenario: A reboot

  defgiven ~r/^both units are installed\z/, _, ctx do
    setup_on(ctx)
    {:ok, %{}}
  end

  defwhen ~r/^\S+ boots\z/, _, ctx do
    # At a boot, systemd starts each enabled unit that multi-user.target wants.
    log = File.read!(Path.join(ctx.tmp, "systemd.log"))

    for name <- ["conductor-metrics", "conductor-node-exporter", "conductor"] do
      assert log =~ "enable #{name}\n"
      assert values(unit(ctx, name), "WantedBy") == ["multi-user.target"]
    end

    {:ok, %{}}
  end

  defthen ~r/^systemd starts both units before the unit conductor\z/, _, ctx do
    for name <- ["conductor-metrics", "conductor-node-exporter"],
        do: assert(values(unit(ctx, name), "Before") == ["conductor.service"])

    {:ok, %{}}
  end
end
