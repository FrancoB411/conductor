defmodule Conductor.Commands.FreshStartTest do
  @moduledoc "FreshStart gives a running Engineer a Fresh Start through the Engineer Adapter (lib/conductor/commands/fresh_start.ex)."

  # Not async: the test GitHost and the test Engineer are named processes.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Commands.FreshStart
  alias Conductor.FakeEngineer
  alias Conductor.Scope

  setup do
    start_supervised!(Fake)
    start_supervised!(FakeEngineer)
    Fake.add_card("conductor#7")
    :ok
  end

  test "gives the running Engineer of the Card a Fresh Start" do
    FakeEngineer.start("conductor#7", "The first prompt.")
    turn("conductor#7", "Stop")

    assert FreshStart.run(Scope.system(), %{card: "conductor#7"}) == :ok
    assert FakeEngineer.fresh_starts() == ["conductor#7"]
    assert FakeEngineer.starts() == ["conductor#7"]
  end

  test "the Fresh Start of red CI gives the first prompt, then the prompt of red CI with each failed check (conductor#274)" do
    Fake.open_pull_request("conductor#7", "c0ffee2")
    Fake.ci_failed("conductor#7")
    FakeEngineer.start("conductor#7", "The first prompt.")
    turn("conductor#7", "Stop")

    params = %{card: "conductor#7", fingerprint: "conductor#7:fresh-start:c0ffee2"}
    assert FreshStart.run(Scope.system(), params) == :ok
    assert [{"conductor#7", prompt}] = FakeEngineer.fresh_start_prompts()
    assert [first, red] = String.split(prompt, "\n\nCI ended red on commit ")
    assert first =~ "read AGENTS.md"
    assert red =~ ~r/\Ac0ffee2 /
    assert red =~ "`test` (log: http://git.test/actions/runs/1/jobs/1)"
  end

  test "waits while the Engineer works on a turn, and types nothing (conductor#274)" do
    FakeEngineer.start("conductor#7", "The first prompt.")
    turn("conductor#7", "UserPromptSubmit")

    assert FreshStart.run(Scope.system(), %{card: "conductor#7"}) == {:snooze, 30}
    assert FakeEngineer.fresh_starts() == []
  end

  test "fails with no Engineer running on the Card, so ObanUniqueJob tries it again" do
    assert FreshStart.run(Scope.system(), %{card: "conductor#7"}) == {:error, :not_running}
    assert FakeEngineer.fresh_starts() == []
  end

  test "an Engineer's Scope may not give an Engineer a Fresh Start" do
    FakeEngineer.start("conductor#7", "The first prompt.")
    engineer = %Scope{account: "engineer-1", role: :engineer}

    assert FreshStart.run(engineer, %{card: "conductor#7"}) == {:error, :unauthorized}
    assert FakeEngineer.fresh_starts() == []
  end

  # The Engineer's hook `hook` writes its state line, as Claude Code's hooks do (conductor#53).
  defp turn(card, hook),
    do: FakeEngineer.write_line(card, FakeEngineer.state_line(hook, DateTime.utc_now(), %{}))
end
