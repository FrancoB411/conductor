defmodule Conductor.Commands.StartEngineerTest do
  @moduledoc "StartEngineer starts one Engineer for each Card through the AI Session Adapter (lib/conductor/commands/start_engineer.ex)."

  # Not async: the test GitHost and the test Engineer are named processes.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Commands.StartEngineer
  alias Conductor.Core.CommandPicker
  alias Conductor.Core.Events.BuildQueue
  alias Conductor.Core.Facts.Card
  alias Conductor.Core.Facts.PullRequest
  alias Conductor.Core.Lifecycle
  alias Conductor.FakeAISession
  alias Conductor.Scope
  alias Conductor.Test.CardText

  # The Owner's approval: the Owner moved the Card out of Draft, so MovedIntoBuild passes (conductor#560).
  @approved %Card{card: "c#1"}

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

  test "the first prompt lists each line of the Enforced Rules of the job's Card text as a task (conductor#260)" do
    line = "Each report names its Card: `test/report_test.exs`."
    text = CardText.valid(put: %{"Enforced Rules" => "- " <> line})

    assert StartEngineer.run(Scope.system(), params(card_text: text)) == :ok
    assert [{"conductor#7", prompt}] = FakeAISession.first_prompts()
    assert prompt =~ "read AGENTS.md"
    assert prompt =~ "### Enforced Rules"
    assert prompt =~ "- [ ] " <> line
  end

  test "the first prompt of a Card of an Epic holds the Feature of the job (conductor#201, conductor#526)" do
    feature = "Feature: F\n  Scenario: S\n    Given a\n    When b\n    Then c\n"

    assert StartEngineer.run(Scope.system(), params(epic: "conductor#m3", feature: feature)) ==
             :ok

    assert [{"conductor#7", prompt}] = FakeAISession.first_prompts()
    assert prompt =~ "Epic conductor#m3"
    assert prompt =~ feature
  end

  test "the first prompt of a Card of no Epic holds no Epic" do
    assert StartEngineer.run(Scope.system(), params([])) == :ok
    assert [{"conductor#7", prompt}] = FakeAISession.first_prompts()
    refute prompt =~ "Epic"
  end

  test "a Card whose Enforced Rules says None gets the first prompt alone" do
    assert StartEngineer.run(Scope.system(), params(card_text: CardText.valid())) == :ok
    assert [{"conductor#7", prompt}] = FakeAISession.first_prompts()
    refute prompt =~ "Enforced Rules"
  end

  # guides/architecture/boundary.md, rule 4 (conductor#526): only a Sensor reads the OutsideWorld. The fake GitHost
  # holds a newer Card text and a milestone of an Epic, so a read of either would change the first prompt.
  test "reads no Card and no milestone from the GitHost: the job holds the Card text and the Epic" do
    Fake.write_card("conductor#7", CardText.valid(put: %{"Enforced Rules" => "- A newer rule."}))
    Fake.add_milestone("conductor", 3, "```gherkin\nFeature: Newer\n```\n", ["conductor#7"])

    assert StartEngineer.run(Scope.system(), params(card_text: CardText.valid())) == :ok
    assert [{"conductor#7", prompt}] = FakeAISession.first_prompts()
    refute prompt =~ "A newer rule."
    refute prompt =~ "Epic"
    assert Fake.reads(:card) == 0
    assert Fake.reads(:milestone) == 0
  end

  test "the CommandPicker puts the Card text and the Epic of the Build queue into the start (conductor#526)" do
    text = CardText.valid(put: %{"Enforced Rules" => "- A rule: `test/a_test.exs`."})

    queue = %BuildQueue{
      waiting: ["conductor#7"],
      running: 0,
      limit: 3,
      card_texts: %{
        "conductor#7" => %{card_text: text, epic: "conductor#m3", feature: "Feature: F\n"}
      }
    }

    assert [start] = queue |> CommandPicker.admit() |> CommandPicker.with_card_text(queue)

    assert %{card_text: ^text, epic: "conductor#m3", feature: "Feature: F\n"} = start

    # The job keeps its args as JSON text, as ObanUniqueJob keeps them.
    args = start |> Jason.encode!() |> Jason.decode!()
    assert StartEngineer.run(Scope.system(), StartEngineer.__params__(args)) == :ok
    assert [{"conductor#7", prompt}] = FakeAISession.first_prompts()
    assert prompt =~ "- [ ] A rule: `test/a_test.exs`."
    assert prompt =~ "Epic conductor#m3"
    assert Fake.reads(:card) == 0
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

    {done, _results} =
      Lifecycle.walk(card, %{column: "Done", approved: @approved, pull_request: merged}, %{})

    assert done.stage == :done

    reopened = %PullRequest{card: card, number: 2, head: "def", ci: "pending"}

    {walk, _results} =
      Lifecycle.walk(
        card,
        %{column: "Build", approved: @approved, spec: [], pull_request: reopened},
        %{}
      )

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

  # The params of a start of conductor#7, as the CommandPicker gives them: with no Card text and no Epic but those of
  # `given`.
  defp params(given),
    do:
      Map.merge(
        %{card: "conductor#7", card_text: nil, epic: nil, feature: nil},
        Map.new(given)
      )
end
