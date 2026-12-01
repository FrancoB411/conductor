defmodule Conductor.Features.Conductor39Test do
  # dendral/conductor#39: make start takes Elixir, Erlang and tmux from the Nix devShell of the run copy's flake.lock.
  # Each step runs the real `make start` in a temporary home (test/support/start_command.ex), then the logic of the Mix
  # task conductor.start with the env vars that make start gave it (conductor#43). The stand-in nix
  # (test/fixtures/shell/nix/nix) puts the stand-in tmux and mix on PATH inside its devShell only, so a step proves
  # which tools came from the devShell. The real devShell is the smoke check of scripts/test-start.sh.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-39.feature"

  alias Conductor.StartCommand

  @moduletag :tmp_dir

  # The arguments of the devShell of each call, as start.sh gives them to nix.
  @develop "--extra-experimental-features nix-command flakes develop"

  setup %{tmp_dir: tmp} do
    ctx = StartCommand.home(tmp)
    StartCommand.session_file(ctx, ["GITEA_TOKEN=read-39", "GITEA_REVIEWER_TOKEN=merge-39"])
    {:ok, ctx |> Map.put(:env, []) |> Map.put(:dir, File.cwd!())}
  end

  # Scenario: A clean machine starts Conductor with one command

  defgiven ~r/^a machine with Nix, git and the harness's session file, and no Elixir or tmux on PATH\z/,
           _,
           ctx do
    env = [
      {"PATH", StartCommand.stand_in_nix() <> ":" <> StartCommand.machine_path(ctx)},
      {"FAKE_NIX_SHELL_PATH", Enum.join(StartCommand.stand_ins(), ":")}
    ]

    {:ok, %{env: env}}
  end

  defwhen ~r/^the TechLead runs make start in a clean clone of Conductor\z/, _, ctx do
    {:ok, StartCommand.make_start(ctx, ctx.env, ctx.dir)}
  end

  defthen ~r/^Conductor runs in the tmux session conductor with the Elixir and Erlang of the run copy's flake.lock\z/,
          _,
          %{code: code, out: out} = ctx do
    assert code == 0, out
    run = StartCommand.run_dir(ctx)

    # The stand-in mix and tmux are on PATH inside the devShell only: the build ran in the devShell.
    assert StartCommand.lines(ctx.mix_log) == [
             "#{run} deps.get",
             "#{run} conductor.start",
             "#{run} ecto.migrate"
           ]

    assert StartCommand.lines(ctx.sessions) == ["conductor"]

    assert Enum.all?(
             StartCommand.lines(ctx.nix_log),
             &String.starts_with?(&1, "#{@develop} #{run} --command ")
           )

    assert [new] = Enum.filter(StartCommand.lines(ctx.tmux_log), &(&1 =~ "new-session"))
    assert String.ends_with?(new, "nix #{@develop} #{run} --command iex -S mix phx.server")
  end

  # Scenario: The run copy's lock picks the tools, not the caller's clone

  defgiven ~r/^the TechLead's clone holds an older flake.lock than origin\/master\z/, _, ctx do
    # The TechLead's clone is a clone of Conductor at an older commit: it holds make start and the old lock.
    for file <- ~w(Makefile scripts/start.sh) do
      File.mkdir_p!(Path.dirname(Path.join(ctx.work, file)))
      File.cp!(file, Path.join(ctx.work, file))
    end

    commit(ctx.work, "flake.lock", "old lock\n")
    commit(ctx.work, "flake.lock", "new lock\n")
    git!(["-C", ctx.work, "push", "--quiet", "origin", "master"])
    git!(["-C", ctx.work, "reset", "--quiet", "--hard", "HEAD~1"])
    {:ok, %{dir: ctx.work}}
  end

  defwhen ~r/^the TechLead runs make start\z/, _, ctx do
    {:ok, StartCommand.make_start(ctx, ctx.env, ctx.dir)}
  end

  defthen ~r/^make start builds and starts Conductor in the devShell of the run copy at origin\/master\z/,
          _,
          %{code: code, out: out} = ctx do
    assert code == 0, out
    run = StartCommand.run_dir(ctx)

    assert File.read!(Path.join(ctx.dir, "flake.lock")) == "old lock\n"
    assert File.read!(Path.join(run, "flake.lock")) == "new lock\n"

    nix = StartCommand.lines(ctx.nix_log)
    assert nix != []
    assert Enum.all?(nix, &String.starts_with?(&1, "#{@develop} #{run} --command "))
    assert Enum.any?(nix, &(&1 =~ "mix deps.get"))
    assert [new] = Enum.filter(StartCommand.lines(ctx.tmux_log), &(&1 =~ "new-session"))
    assert String.ends_with?(new, "nix #{@develop} #{run} --command iex -S mix phx.server")
  end

  # Scenario: A devShell that fails leaves the old Conductor running

  defgiven ~r/^a running Conductor\z/, _, ctx do
    File.write!(ctx.sessions, "conductor\n")
    :ok
  end

  defgiven ~r/^a flake.lock on origin\/master whose devShell does not build\z/, _, ctx do
    {:ok, %{env: [{"FAKE_NIX_FAIL", "1"} | ctx.env]}}
  end

  defthen ~r/^make start exits with an error that names the devShell\z/, _, %{
    code: code,
    out: out
  } do
    assert code != 0
    assert out =~ ~r/start: .*devShell/
  end

  defthen ~r/^the old Conductor keeps running in the tmux session conductor\z/, _, ctx do
    assert StartCommand.lines(ctx.sessions) == ["conductor"]
    refute Enum.any?(StartCommand.lines(ctx.tmux_log), &(&1 =~ ~r/kill-session|new-session/))
    assert StartCommand.lines(ctx.mix_log) == []
  end

  # Scenario: A machine with no Nix starts Conductor as before

  defgiven ~r/^a machine with no nix on PATH, and mix and tmux on PATH\z/, _, ctx do
    path = Enum.join(StartCommand.stand_ins() ++ [StartCommand.machine_path(ctx)], ":")
    {:ok, %{env: [{"PATH", path}]}}
  end

  defthen ~r/^make start starts Conductor with the tools on PATH\z/,
          _,
          %{code: code, out: out} = ctx do
    assert code == 0, out
    run = StartCommand.run_dir(ctx)

    assert StartCommand.lines(ctx.mix_log) == [
             "#{run} deps.get",
             "#{run} conductor.start",
             "#{run} ecto.migrate"
           ]

    assert StartCommand.lines(ctx.nix_log) == []

    assert [new] = Enum.filter(StartCommand.lines(ctx.tmux_log), &(&1 =~ "new-session"))
    assert String.ends_with?(new, ".env iex -S mix phx.server")
  end

  defthen ~r/^make start prints one warning that names Nix\z/, _, %{out: out} do
    assert [warning] = out |> String.split("\n") |> Enum.filter(&(&1 =~ "warning"))
    assert warning =~ "Nix"
  end

  defp commit(work, file, text) do
    File.write!(Path.join(work, file), text)
    git!(["-C", work, "add", "--all"])
    git!(["-C", work | ~w(-c user.name=t -c user.email=t@t commit --quiet -m) ++ [file]])
  end

  defp git!(args) do
    {out, 0} = System.cmd("git", args, stderr_to_stdout: true)
    out
  end
end
