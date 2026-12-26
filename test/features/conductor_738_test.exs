defmodule Conductor.Features.Conductor738Test do
  # dendral/conductor#738: `conductor start` waits until a copy holds the Lock and names it, or exits with an error and
  # prints the last lines of the server log. Each scenario runs the real command (scripts/conductor) on a unit whose
  # start leaves a stand-in copy (Conductor.Test.StartCopy).
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-738.feature"

  alias Conductor.Test.ConductorCommand
  alias Conductor.Test.StartCopy

  @moduletag :tmp_dir

  setup %{tmp_dir: tmp}, do: {:ok, ConductorCommand.setup(tmp)}

  defgiven ~r/^no copy of Conductor runs\z/, _, ctx do
    ConductorCommand.unit(ctx, StartCopy.works_once_awaited(ctx.home, ctx.sessions))
    {:ok, %{}}
  end

  defgiven ~r/^a copy that ends before it holds the Lock\z/, _, ctx do
    lines = for n <- 1..25, do: "line #{n} of the crash"
    ConductorCommand.unit(ctx, StartCopy.crashes(ctx.home, ctx.sessions, lines))
    {:ok, %{}}
  end

  defgiven ~r/^a copy holds the Lock\z/, _, ctx do
    ConductorCommand.unit(ctx, StartCopy.works(ctx.home, ctx.sessions))
    assert {_out, 0} = ConductorCommand.run(ctx, "start")
    # The next start runs on the copy that works, and starts none.
    ConductorCommand.unit(ctx, "true")
    {:ok, %{}}
  end

  defwhen ~r/^the user types "conductor start"\z/, _, ctx do
    {out, code} = ConductorCommand.run(ctx, "start")
    {:ok, %{out: out, code: code}}
  end

  defthen ~r/^the command waits until a copy holds the Lock, for at most 2 minutes\z/, _, ctx do
    assert ctx.out =~ "The command waits until it holds the Lock, for at most 120 s."
    {:ok, %{}}
  end

  defthen ~r/^it prints the copy that works and exits with 0\z/, _, ctx do
    assert ctx.out =~ "conductor: blue works at commit abc1234.\n"
    assert ctx.code == 0
    {:ok, %{}}
  end

  defthen ~r/^the command exits with an error\z/, _, ctx do
    assert ctx.code == 1
    assert ctx.out =~ "the start failed: the new copy ended before it held the Lock."
    {:ok, %{}}
  end

  defthen ~r/^it prints the last lines of the server log\z/, _, ctx do
    shown = Regex.scan(~r/line (\d+) of the crash/, ctx.out, capture: :all_but_first)
    assert List.flatten(shown) == Enum.map(6..25, &to_string/1)
    {:ok, %{}}
  end

  defthen ~r/^the command prints the copy that works with no wait\z/, _, ctx do
    assert ctx.code == 0, ctx.out
    assert ctx.out =~ "conductor: blue works at commit abc1234.\n"
    refute ctx.out =~ "The command waits"
    {:ok, %{}}
  end
end
