defmodule Conductor.Features.Conductor115Test do
  # dendral/conductor#115: Conductor reads all its settings from its own .env, named in .env.example, so anyone can run
  # it with no Dendral setup. The third scenario is the README part of the release (the TechLead's comment of
  # 2026-12-05); conductor#389 moved the start steps from the README to guides/start.md. Each start runs the real
  # `make start` in a temporary home (test/support/start_command.ex), with the stand-in nix, mix and tmux, then the
  # logic of the Mix task conductor.start; so no real Conductor starts. Each copy reads the .env again at its boot
  # (config/runtime.exs, Conductor.Runtime.Deploy.Settings). The real start on a fresh machine, with a real Nix that
  # downloads the tools, is the smoke test of the Card.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: steps load config/runtime.exs with process-wide env vars.
  use Cabbage.Feature, async: false, file: "conductor-115.feature"

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.StartCommand

  @moduletag :tmp_dir

  # The settings of a copy that make start and a Deploy give it, besides the .env.
  @copy %{
    "CONDUCTOR_COPY" => "blue",
    "DATABASE_PATH" => "/home/u/conductor/conductor.db",
    "SECRET_KEY_BASE" => "a-secret-key-value",
    "PORT" => "4011",
    "ENGINEER_FOLDER" => "/home/u/conductor-engineers"
  }

  setup %{tmp_dir: tmp} do
    {:ok, StartCommand.home(tmp) |> Map.put(:env, [])}
  end

  # Scenario: No Owner is set

  defgiven ~r/^CONDUCTOR_OWNER is not set\z/, _, ctx do
    # A copy of .env.example with every other required value, and the Owner's line left empty.
    StartCommand.env_file(ctx, ["GITEA_TOKEN=read-115", "CONDUCTOR_OWNER="])
    :ok
  end

  defwhen ~r/^Conductor starts\z/, _, ctx do
    # Both starts: make start, and a release that loads config/runtime.exs with the env of a copy and no Owner.
    settings = Map.merge(@copy, settings_of(ctx) |> Map.delete("CONDUCTOR_OWNER"))

    release =
      assert_raise RuntimeError, fn ->
        StartCommand.config(Map.put(settings, "HOME", ctx.home), :prod)
      end

    {:ok, ctx |> StartCommand.make_start() |> Map.put(:release, release)}
  end

  defthen ~r/^it does not start\z/, _, %{code: code, started: started} = ctx do
    assert code != 0
    assert started == nil
    assert StartCommand.lines(ctx.mix_log) == []
    assert StartCommand.lines(ctx.tmux_log) == []
    refute File.exists?(StartCommand.run_dir(ctx))
  end

  defthen ~r/^its error names CONDUCTOR_OWNER\z/, _, %{out: out, release: release} do
    assert out =~ "CONDUCTOR_OWNER"
    refute out =~ "read-115"
    assert release.message =~ "environment variable CONDUCTOR_OWNER is missing"
  end

  # Scenario: A fresh start from .env

  defgiven ~r/^a .env made from .env.example with every value filled in\z/, _, ctx do
    names = example_names()
    values = Map.new(names, &{&1, value(&1, ctx)})
    path = StartCommand.env_path(ctx)
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, Enum.map_join(names, &"#{&1}=#{values[&1]}\n"))
    {:ok, %{values: values}}
  end

  defgiven ~r/^no harness settings file and no harness token names\z/, _, ctx do
    # StartCommand.run/3 unsets the harness's token names in the env of make start.
    refute File.exists?(Path.join(ctx.home, ".config/dendral/session.env"))
    :ok
  end

  defwhen ~r/^the Owner runs make start\z/, _, ctx do
    {:ok, StartCommand.make_start(ctx, ctx.env)}
  end

  defthen ~r/^Conductor starts and reads the Board\z/, _, ctx do
    StartCommand.assert_built(ctx)
    assert StartCommand.lines(ctx.sessions) == ["conductor"]
    values = Map.get(ctx, :values, settings_of(ctx))

    # Blue gets the settings of the .env from make start. A Deploy starts Green with the env of the copy that works,
    # and the names of Green on top. That copy may run older code, whose env holds no setting of the .env: only the
    # harness's tokens and the names that make start gave the copy. Green reads the .env at its boot, so it gets the
    # same settings, and keeps its port and name.
    blue = StartCommand.conductor_env(ctx) |> Map.put("HOME", ctx.home)

    green = %{
      "HOME" => ctx.home,
      "CONDUCTOR_COPY" => "green",
      "PORT" => "4012",
      "DATABASE_PATH" => blue["DATABASE_PATH"],
      "SECRET_KEY_BASE" => blue["SECRET_KEY_BASE"],
      "ENGINEER_FOLDER" => blue["ENGINEER_FOLDER"],
      "GITEA_TOKEN" => "an-older-token",
      "harness_gitea_reviewer_token" => "a-harness-token"
    }

    assert StartCommand.config(green, :prod)[Conductor.Runtime.Deploy][:copy] == "green"
    assert StartCommand.config(green, :prod)[ConductorWeb.Endpoint][:url][:port] == 4012

    for env <- [blue, green] do
      config = StartCommand.config(env, :prod)
      gitea = config[Gitea]

      # The Board read of the GitHost Adapter goes to the Git host, organization and project of the .env.
      assert {gitea[:url], gitea[:org], gitea[:project], gitea[:read_token]} ==
               {values["GITEA_URL"], values["GITEA_ORG"], values["GITEA_PROJECT"],
                values["GITEA_TOKEN"]}

      assert config[Conductor.Inputs.API.Authenticator][:owner] == values["CONDUCTOR_OWNER"]
    end
  end

  # Scenario: A stranger runs Conductor from the README in under ten minutes

  defgiven ~r/^a fresh machine with only git and Nix, and no Dendral setup\z/, _, ctx do
    env = [
      {"PATH", StartCommand.stand_in_nix() <> ":" <> StartCommand.machine_path(ctx)},
      {"FAKE_NIX_SHELL_PATH", Enum.join(StartCommand.stand_ins(), ":")}
    ]

    refute File.exists?(Path.join(ctx.home, ".config/dendral"))
    {:ok, %{env: env, began: System.monotonic_time(:second)}}
  end

  defgiven ~r/^a .env made from .env.example with a Gitea URL, a token and an Owner account\z/,
           _,
           ctx do
    StartCommand.env_file(ctx, ["GITEA_TOKEN=read-115"])
    :ok
  end

  defwhen ~r/^the stranger follows guides\/start.md, which names one command to start Conductor\z/,
          _,
          ctx do
    readme = File.read!("guides/start.md")

    # The shell blocks of "## Start": each step before the last makes the .env, but the one-time root setup, and the
    # last is the one command (conductor#622: `conductor start`).
    {steps, [start]} = readme |> start_blocks() |> Enum.split(-1)
    assert start == "conductor start"
    assert [_] = Regex.scan(~r/^[ \t]*conductor start[ \t]*\n/m, readme)
    {[_root_setup], steps} = Enum.split_with(steps, &String.starts_with?(&1, "sudo "))

    # The steps, run in a fresh home, put a copy of .env.example where make start reads it.
    home = Path.join(ctx.home, "readme")
    File.mkdir_p!(home)

    for step <- steps,
        do: assert({_, 0} = System.cmd("bash", ["-c", step], env: [{"HOME", home}]))

    assert File.read!(StartCommand.env_path(home)) == File.read!(".env.example")

    {:ok, ctx |> StartCommand.make_start(ctx.env) |> Map.put(:readme, readme)}
  end

  defthen ~r/^less than ten minutes pass from the clone to the first Board read\z/, _, ctx do
    assert System.monotonic_time(:second) - ctx.began < 600
  end

  defthen ~r/^the README and the start guide name no Dendral host, no Owner name and no harness file\z/,
          _,
          %{readme: guide} do
    readme = File.read!("README.md") <> guide
    refute readme =~ ~r/dendral-git|gitea:3000|127\.0\.0\.1:3000/i
    # The README gives no setting a value, so it names no Owner account and no token.
    refute readme =~ ~r/^[ \t]*(?:export[ \t]+)?[A-Z][A-Z0-9_]*=\S/m
    refute readme =~ ~r/session\.env|\.config\/dendral|harness_/
  end

  # The commands of each `sh` block of the section "## The steps" of the start guide.
  defp start_blocks(readme) do
    [_, section | _] = String.split(readme, ~r/^## The steps\n/m)
    [section | _] = String.split(section, ~r/^## /m)
    for [_, block] <- Regex.scan(~r/```sh\n(.*?)```/s, section), do: String.trim(block)
  end

  # The names of .env.example: each `NAME=` line, and each optional `# NAME=` line.
  defp example_names do
    for [_, name] <- Regex.scan(~r/^(?:# )?([A-Z][A-Z0-9_]*)=/m, File.read!(".env.example")),
        do: name
  end

  # The settings of the .env of the scenario, as a map.
  defp settings_of(ctx) do
    ctx
    |> StartCommand.env_path()
    |> File.read!()
    |> String.split("\n", trim: true)
    |> Map.new(&(&1 |> String.split("=", parts: 2) |> List.to_tuple()))
  end

  # A value for each name of .env.example that a start can use.
  defp value("PORT", _ctx), do: "4999"
  defp value("POOL_SIZE", _ctx), do: "3"
  defp value("NO_CI_STARTED_AFTER", _ctx), do: "600"
  defp value(name, _ctx) when name in ~w(PHX_SERVER BOARD_POLLER_ENABLED), do: "true"
  defp value("CONDUCTOR_REPO", ctx), do: ctx.origin
  defp value("DATABASE_PATH", ctx), do: Path.join(ctx.home, "conductor/conductor.db")
  defp value("ENGINEER_FOLDER", ctx), do: Path.join(ctx.home, "conductor-engineers")
  defp value("GITEA_URL", _ctx), do: "http://git.example:3000"
  defp value(name, _ctx), do: "value-" <> String.downcase(name)
end
