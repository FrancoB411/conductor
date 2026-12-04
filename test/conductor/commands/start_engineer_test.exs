defmodule Conductor.Commands.StartEngineerTest do
  @moduledoc "StartEngineer starts one Engineer for each Card through the Engineer Adapter (lib/conductor/commands/start_engineer.ex)."

  # Not async: the test GitHost and the test Engineer are named processes.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Commands.StartEngineer
  alias Conductor.FakeEngineer
  alias Conductor.Scope

  setup do
    start_supervised!(Fake)
    start_supervised!(FakeEngineer)
    Fake.add_card("conductor#7")
    :ok
  end

  test "starts the Engineer of the Card through the Adapter in config, then adds the Building label" do
    assert StartEngineer.run(Scope.system(), %{card: "conductor#7"}) == :ok
    assert FakeEngineer.starts() == ["conductor#7"]
    assert Fake.labels("conductor#7") == ["Building"]
  end

  test "starts nothing when an Engineer runs on the Card, and still adds the label" do
    FakeEngineer.start("conductor#7", "The first prompt.")

    assert StartEngineer.run(Scope.system(), %{card: "conductor#7"}) == :ok
    assert FakeEngineer.starts() == ["conductor#7"]
    assert Fake.labels("conductor#7") == ["Building"]
  end

  test "an Engineer's Scope may not start an Engineer" do
    engineer = %Scope{account: "engineer-1", role: :engineer}
    assert StartEngineer.run(engineer, %{card: "conductor#7"}) == {:error, :unauthorized}
    assert FakeEngineer.starts() == []
  end

  test "no file of the Commands names an AI tool: the Engineer Adapter's module in config knows the tool" do
    for file <- Path.wildcard("lib/conductor/commands/**/*.ex") do
      refute File.read!(file) =~ ~r/claude|anthropic|codex|openai|gemini|copilot|aider|cursor/i,
             file
    end

    assert Application.fetch_env!(:conductor, :engineer) == Conductor.FakeEngineer
  end
end
