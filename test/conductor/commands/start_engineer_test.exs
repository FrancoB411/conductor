defmodule Conductor.Commands.StartEngineerTest do
  @moduledoc "StartEngineer starts one Engineer for each Card through the AI Session Adapter (lib/conductor/commands/start_engineer.ex)."

  # Not async: the test GitHost and the test Engineer are named processes.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Commands.StartEngineer
  alias Conductor.Core.CommandPicker
  alias Conductor.Core.Events.BuildQueue
  alias Conductor.Core.Facts.PullRequest
  alias Conductor.Core.Lifecycle
  alias Conductor.FakeAISession
  alias Conductor.Scope
  alias Conductor.Test.CardText

  setup do
    start_supervised!(Fake)
    start_supervised!(FakeAISession)
    Fake.add_card("conductor#7")
    :ok
  end

  test "starts the Engineer of the Card through the Adapter in config, then adds the Building label" do
    assert StartEngineer.run(Scope.system(), %{card: "conductor#7"}) == :ok
    assert FakeAISession.starts() == ["conductor#7"]
    assert Fake.labels("conductor#7") == ["Building"]
  end

  test "the first prompt lists each line of the Card's Rules It Keeps as a task (conductor#260)" do
    line = "Each report names its Card: `test/report_test.exs`."

    Fake.write_card(
      "conductor#7",
      CardText.valid(put: %{"Rules It Keeps" => "- " <> line})
    )

    assert StartEngineer.run(Scope.system(), %{card: "conductor#7"}) == :ok
    assert [{"conductor#7", prompt}] = FakeAISession.first_prompts()
    assert prompt =~ "read AGENTS.md"
    assert prompt =~ "### Rules It Keeps"
    assert prompt =~ "- [ ] " <> line
  end

  test "the first prompt of a Card of an Epic holds the Epic's Feature (conductor#201)" do
    Fake.add_card("conductor#300")
    feature = "Feature: F\n  Scenario: S\n    Given a\n    When b\n    Then c\n"
    Fake.write_card("conductor#300", "### Epic\n```gherkin\n" <> feature <> "```\n")
    Fake.write_card("conductor#7", "### Now We Can\nAll.\n\nEpic: conductor#300\n")

    assert StartEngineer.run(Scope.system(), %{card: "conductor#7"}) == :ok
    assert [{"conductor#7", prompt}] = FakeAISession.first_prompts()
    assert prompt =~ "Epic conductor#300"
    assert prompt =~ feature
  end

  test "the first prompt of a Card of an Epic with no Feature holds no Epic" do
    Fake.add_card("conductor#300")
    Fake.write_card("conductor#7", "### Now We Can\nAll.\n\nEpic: conductor#300\n")

    assert StartEngineer.run(Scope.system(), %{card: "conductor#7"}) == :ok
    assert [{"conductor#7", prompt}] = FakeAISession.first_prompts()
    refute prompt =~ "Epic"
  end

  test "a Card whose Rules It Keeps says None gets the first prompt alone" do
    Fake.write_card("conductor#7", CardText.valid())

    assert StartEngineer.run(Scope.system(), %{card: "conductor#7"}) == :ok
    assert [{"conductor#7", prompt}] = FakeAISession.first_prompts()
    refute prompt =~ "Rules It Keeps"
  end

  test "starts nothing when an Engineer runs on the Card, and still adds the label" do
    FakeAISession.start("conductor#7", "The first prompt.")

    assert StartEngineer.run(Scope.system(), %{card: "conductor#7"}) == :ok
    assert FakeAISession.starts() == ["conductor#7"]
    assert Fake.labels("conductor#7") == ["Building"]
  end

  # The StateKeeper deletes a Card's jobs at Done, so a Card reopened after Done has no start job to drop a second
  # start (conductor#196). Its walk gives Build, the Card waits in the Build queue, the CommandPicker picks the start
  # again (conductor#203), and StartEngineer asks the AI Session Adapter (`running?/1`): the Engineer that still runs
  # gets no second start (ADR 0005, item 1).
  test "a Card reopened after Done, with no start job left, gets no second Engineer" do
    card = "conductor#7"
    FakeAISession.start(card, "The first prompt.")

    merged = %PullRequest{card: card, number: 1, head: "abc", ci: "success", merged: true}
    {done, _results} = Lifecycle.walk(card, %{column: "Done", pull_request: merged}, %{})
    assert done.stage == :done

    reopened = %PullRequest{card: card, number: 2, head: "def", ci: "pending"}

    {walk, _results} =
      Lifecycle.walk(card, %{column: "Build", spec: [], pull_request: reopened}, %{})

    assert walk.stage == :build

    queue = %BuildQueue{waiting: [card], running: 0, limit: 3}
    assert [%{command: :start_engineer} = start] = CommandPicker.admit(queue)

    assert StartEngineer.run(Scope.system(), start) == :ok
    assert FakeAISession.starts() == [card]
  end

  test "an Engineer's Scope may not start an Engineer" do
    engineer = %Scope{account: "engineer-1", role: :engineer}
    assert StartEngineer.run(engineer, %{card: "conductor#7"}) == {:error, :unauthorized}
    assert FakeAISession.starts() == []
  end

  test "no file of the Commands names an AI tool: the AI Session Adapter's module in config knows the tool" do
    for file <- Path.wildcard("lib/conductor/commands/**/*.ex") do
      refute File.read!(file) =~ ~r/claude|anthropic|codex|openai|gemini|copilot|aider|cursor/i,
             file
    end

    assert Application.fetch_env!(:conductor, :ai_session) == Conductor.FakeAISession
  end
end
