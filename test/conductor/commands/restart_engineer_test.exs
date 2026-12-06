defmodule Conductor.Commands.RestartEngineerTest do
  @moduledoc """
  RestartEngineer restarts the Engineer of one Card through the Engineer Adapter, and may swap its model or its tool
  (lib/conductor/commands/restart_engineer.ex, conductor#212).
  """

  # Not async: the test Engineer is a named process, and a test changes the app's config of the tools.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.Engineer
  alias Conductor.Commands.RestartEngineer
  alias Conductor.FakeEngineer
  alias Conductor.Scope

  setup do
    start_supervised!(FakeEngineer)
    # The first prompt reads the Card's Epic (conductor#201): this Card names none.
    start_supervised!(Conductor.Adapters.GitHost.Fake)
    Conductor.Adapters.GitHost.Fake.add_card("conductor#7")
    :ok
  end

  test "restarts the Engineer of the Card on the model it names, with its first prompt, and no other Engineer" do
    FakeEngineer.start("conductor#7", "The first prompt.")
    FakeEngineer.start("conductor#8", "The first prompt.")

    assert RestartEngineer.run(Scope.system(), %{card: "conductor#7", model: "sonnet", tool: nil}) ==
             :ok

    assert [
             {:start, "conductor#7", _p7},
             {:start, "conductor#8", _p8},
             {:stop, "conductor#7"},
             {:model, "conductor#7", "sonnet"},
             {:start, "conductor#7", prompt}
           ] = FakeEngineer.calls()

    assert prompt =~ "You are the Engineer of Card conductor#7."
    assert FakeEngineer.running?("conductor#8")
  end

  test "with no model, the Engineer keeps its model" do
    FakeEngineer.start("conductor#7", "The first prompt.")

    assert RestartEngineer.run(Scope.system(), %{card: "conductor#7"}) == :ok
    refute Enum.any?(FakeEngineer.calls(), &match?({:model, _card, _model}, &1))
    assert FakeEngineer.running?("conductor#7")
  end

  test "a model that the config does not list restarts nothing, and the error names the listed models" do
    FakeEngineer.start("conductor#7", "The first prompt.")

    assert RestartEngineer.run(Scope.system(), %{card: "conductor#7", model: "gpt", tool: nil}) ==
             {:error, "no model named gpt; the models are opus, sonnet"}

    assert FakeEngineer.stops() == []
  end

  test "a tool that the config does not list restarts nothing, and the error names the listed tools" do
    FakeEngineer.start("conductor#7", "The first prompt.")

    assert RestartEngineer.run(Scope.system(), %{card: "conductor#7", model: nil, tool: "hermes"}) ==
             {:error, "no tool named hermes; the tools are fake"}

    assert FakeEngineer.stops() == []
  end

  test "an Engineer's Scope may not restart an Engineer" do
    FakeEngineer.start("conductor#7", "The first prompt.")
    engineer = %Scope{account: "engineer-1", role: :engineer}

    assert RestartEngineer.run(engineer, %{card: "conductor#7"}) == {:error, :unauthorized}
    assert FakeEngineer.stops() == []
  end

  test "the TechLead's Scope may restart an Engineer" do
    FakeEngineer.start("conductor#7", "The first prompt.")

    assert RestartEngineer.run(%Scope{account: Scope.tech_lead_account(), role: :tech_lead}, %{
             card: "conductor#7"
           }) == :ok
  end

  describe "a swap of the tool" do
    setup do
      tools = Application.fetch_env!(:conductor, :engineer_tools)
      on_exit(fn -> Application.put_env(:conductor, :engineer_tools, tools) end)

      Application.put_env(:conductor, :engineer_tools, %{
        "fake" => FakeEngineer,
        "other" => Conductor.SecondFakeEngineer
      })

      start_supervised!(Conductor.SecondFakeEngineer)
      :ok
    end

    test "ends the session on the old tool, then starts the Engineer on the new tool with the new tool's model" do
      FakeEngineer.start("conductor#7", "The first prompt.")

      assert Engineer.restart("conductor#7", "other-model", "other") == :ok
      assert FakeEngineer.stops() == ["conductor#7"]
      assert [{"conductor#7", "other-model"}] = Conductor.SecondFakeEngineer.restarts()
      refute FakeEngineer.running?("conductor#7")
      assert Engineer.running?("conductor#7")
    end

    test "with no tool named, the Engineer restarts on the tool that runs it" do
      :ok = Engineer.restart("conductor#7", nil, "other")
      :ok = Engineer.restart("conductor#7", "other-model", nil)

      assert [{"conductor#7", nil}, {"conductor#7", "other-model"}] =
               Conductor.SecondFakeEngineer.restarts()

      assert FakeEngineer.calls() == []
    end

    test "a model of the old tool that the new tool does not list restarts nothing" do
      FakeEngineer.start("conductor#7", "The first prompt.")

      assert Engineer.restart("conductor#7", "opus", "other") ==
               {:error, "no model named opus; the models are other-model"}

      assert FakeEngineer.stops() == []
    end
  end
end
