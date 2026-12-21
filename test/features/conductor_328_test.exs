defmodule Conductor.Features.Conductor328Test do
  # dendral/conductor#328: make start passes the new Conductor session every name of .env.example that has a value, and
  # no other name of its env. Each start runs Conductor.Start.run/1 with each outside effect replaced, as
  # test/conductor/start_test.exs does, so no real tmux, mix or git runs; the steps read the env file that it writes.
  # The Given steps read the names of the real .env.example, as Conductor.Start takes them when it compiles.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-328.feature"

  alias Conductor.Start
  alias Conductor.Start.EnvExample

  @moduletag :tmp_dir

  setup %{tmp_dir: tmp} do
    {:ok, %{home: tmp, env: %{"HOME" => tmp, "PATH" => "/bin"}}}
  end

  defgiven ~r/^.env.example names (?<name>\w+)\z/, %{name: name}, _ctx do
    assert name in EnvExample.names()
    :ok
  end

  defgiven ~r/^.env.example does not name (?<name>\w+)\z/, %{name: name}, _ctx do
    refute name in EnvExample.names()
    :ok
  end

  defgiven ~r/^the env of make start sets (?<name>\w+)\z/, %{name: name}, ctx do
    {:ok, %{env: Map.put(ctx.env, name, "value-of-#{name}")}}
  end

  defwhen ~r/^the start writes the env file of the new session\z/, _, ctx do
    # The new session deletes the env file when it reads it; this tmux starts no session, so the file stays.
    cmd = fn
      "tmux", ["has-session" | _] -> {"can't find session: conductor", 1}
      "git", _ -> {"abc1234\n", 0}
      _, _ -> {"", 0}
    end

    ok = fn _run, _env -> :ok end

    assert :ok =
             Start.run(
               env: ctx.env,
               cmd: cmd,
               build: ok,
               migrate: ok,
               say: fn _line -> :ok end,
               program: fn _env -> :ok end,
               browser: fn _env -> [] end
             )

    {:ok, %{env_file: File.read!(Path.join(ctx.home, "conductor/blue.env"))}}
  end

  defthen ~r/^the env file holds (?<name>\w+)\z/, %{name: name}, ctx do
    assert ctx.env_file =~ "export #{name}='value-of-#{name}'\n"
  end

  defthen ~r/^the env file does not hold (?<name>\w+)\z/, %{name: name}, ctx do
    refute ctx.env_file =~ name
  end
end
