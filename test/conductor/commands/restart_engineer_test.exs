defmodule Conductor.Commands.RestartEngineerTest do
  @moduledoc """
  RestartEngineer restarts the Engineer of one Card through the AI Session Adapter, and may swap its model or its tool
  (lib/conductor/commands/restart_engineer.ex, conductor#212).
  """

  # Not async: the test GitHost and the test Engineer are named processes, and a test changes the config of the tools.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.AISession
  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Commands.RestartEngineer
  alias Conductor.FakeAISession
  alias Conductor.Scope
  alias Conductor.SecondFakeAISession
  alias Conductor.Test.CardText

  setup do
    start_supervised!(Fake)
    start_supervised!(FakeAISession)
    Fake.add_card("conductor#7")
    :ok
  end

  test "restarts the Engineer of the Card on the model it names, with its first prompt, and no other Engineer" do
    FakeAISession.start("conductor#7", "The first prompt.")
    FakeAISession.start("conductor#8", "The first prompt.")

    assert RestartEngineer.run(Scope.system(), %{card: "conductor#7", model: "sonnet", tool: nil}) ==
             :ok

    assert [
             {:start, "conductor#7", _p7},
             {:start, "conductor#8", _p8},
             {:stop, "conductor#7"},
             {:model, "conductor#7", "sonnet"},
             {:start, "conductor#7", prompt}
           ] = FakeAISession.calls()

    assert prompt =~ "You are the Engineer of Card conductor#7."
    assert FakeAISession.running?("conductor#8")
  end

  test "the first prompt lists the Enforced Rules of the job's Card text and holds its Epic (conductor#526)" do
    FakeAISession.start("conductor#7", "The first prompt.")

    params = %{
      card: "conductor#7",
      card_text: CardText.valid(put: %{"Enforced Rules" => "- A rule: `test/a_test.exs`."}),
      epic: "conductor#m3",
      feature: "Feature: F\n"
    }

    assert RestartEngineer.run(Scope.system(), params) == :ok
    assert {:start, "conductor#7", prompt} = List.last(FakeAISession.calls())
    assert prompt =~ "- [ ] A rule: `test/a_test.exs`."
    assert prompt =~ "Epic conductor#m3"
  end

  # guides/architecture/boundary.md, rule 4 (conductor#526): only a Sensor reads the OutsideWorld. The fake GitHost
  # holds a newer Card text and a milestone of an Epic, so a read of either would change the first prompt.
  test "reads no Card and no milestone from the GitHost" do
    Fake.write_card("conductor#7", CardText.valid(put: %{"Enforced Rules" => "- A newer rule."}))
    Fake.add_milestone("conductor", 3, "```gherkin\nFeature: Newer\n```\n", ["conductor#7"])
    FakeAISession.start("conductor#7", "The first prompt.")

    params = %{card: "conductor#7", card_text: CardText.valid(), epic: nil, feature: nil}
    assert RestartEngineer.run(Scope.system(), params) == :ok
    assert {:start, "conductor#7", prompt} = List.last(FakeAISession.calls())
    refute prompt =~ "A newer rule."
    refute prompt =~ "Epic"
    assert Fake.reads(:card) == 0
    assert Fake.reads(:milestone) == 0
  end

  test "with no model, the Engineer keeps its model" do
    FakeAISession.start("conductor#7", "The first prompt.")

    assert RestartEngineer.run(Scope.system(), %{card: "conductor#7"}) == :ok
    refute Enum.any?(FakeAISession.calls(), &match?({:model, _card, _model}, &1))
    assert FakeAISession.running?("conductor#7")
  end

  test "a model that the config does not list restarts nothing, and the error names the listed models" do
    FakeAISession.start("conductor#7", "The first prompt.")

    assert RestartEngineer.run(Scope.system(), %{card: "conductor#7", model: "gpt", tool: nil}) ==
             {:error, "no model named gpt; the models are opus, sonnet"}

    assert FakeAISession.stops() == []
  end

  test "a tool that the config does not list restarts nothing, and the error names the listed tools" do
    FakeAISession.start("conductor#7", "The first prompt.")

    assert RestartEngineer.run(Scope.system(), %{card: "conductor#7", model: nil, tool: "hermes"}) ==
             {:error, "no tool named hermes; the tools are fake"}

    assert FakeAISession.stops() == []
  end

  test "an Engineer's Scope may not restart an Engineer" do
    FakeAISession.start("conductor#7", "The first prompt.")
    engineer = %Scope{account: "engineer-1", role: :engineer}

    assert RestartEngineer.run(engineer, %{card: "conductor#7"}) == {:error, :unauthorized}
    assert FakeAISession.stops() == []
  end

  test "the TechLead's Scope may restart an Engineer" do
    FakeAISession.start("conductor#7", "The first prompt.")

    assert RestartEngineer.run(%Scope{account: Scope.tech_lead_account(), role: :tech_lead}, %{
             card: "conductor#7"
           }) == :ok
  end

  describe "a swap of the tool" do
    setup do
      tools = Application.fetch_env!(:conductor, :ai_session_tools)
      on_exit(fn -> Application.put_env(:conductor, :ai_session_tools, tools) end)

      Application.put_env(:conductor, :ai_session_tools, %{
        "fake" => FakeAISession,
        "other" => Conductor.SecondFakeAISession
      })

      start_supervised!(Conductor.SecondFakeAISession)
      :ok
    end

    test "ends the session on the old tool, then starts the Engineer on the new tool with the new tool's model" do
      FakeAISession.start("conductor#7", "The first prompt.")

      assert AISession.restart("conductor#7", "other-model", "other", [], nil) == :ok
      assert FakeAISession.stops() == ["conductor#7"]
      assert [{"conductor#7", "other-model"}] = SecondFakeAISession.restarts()
      refute FakeAISession.running?("conductor#7")
      assert AISession.running?("conductor#7")
    end

    test "with no tool named, the Engineer restarts on the tool that runs it" do
      :ok = AISession.restart("conductor#7", nil, "other", [], nil)
      :ok = AISession.restart("conductor#7", "other-model", nil, [], nil)

      assert [{"conductor#7", nil}, {"conductor#7", "other-model"}] =
               SecondFakeAISession.restarts()

      assert FakeAISession.calls() == []
    end

    test "a model of the old tool that the new tool does not list restarts nothing" do
      FakeAISession.start("conductor#7", "The first prompt.")

      assert AISession.restart("conductor#7", "opus", "other", [], nil) ==
               {:error, "no model named opus; the models are other-model"}

      assert FakeAISession.stops() == []
    end
  end
end
