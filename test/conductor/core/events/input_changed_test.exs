defmodule Conductor.Core.Events.InputChangedTest do
  @moduledoc """
  InputChanged names each change of an approved input once (lib/conductor/core/events/input_changed.ex). A reported
  change is never reported again: a change marker on the Card holds its key, and the Events read that marker, not the
  saved Facts (conductor#543).
  """

  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Conductor.Core.Approval
  alias Conductor.Core.Events.InputChanged
  alias Conductor.Core.Facts
  alias Conductor.Core.Facts.Card
  alias Conductor.Core.Facts.PullRequest
  alias Conductor.Test.CardText

  @irreversible "change/irreversible"
  @approved %Card{card: "c#1", body: CardText.valid(), labels: []}
  @stories [
    CardText.valid(),
    CardText.valid(story: "Feature: Another\n  Scenario: It runs\n    Given a Card\n")
  ]
  @files ["AGENTS.md", "PHOENIX.md", "lib/conductor.ex"]

  # The Facts of the Card in Build whose approval comment Conductor wrote and read back, and that comment.
  defp approved do
    moved = Facts.put(%{column: "Build"}, @approved)
    [approval] = Approval.changes(read(moved, []))
    {read(moved, [approval.text]), [approval.text]}
  end

  defp read(facts, comments), do: Facts.put(facts, Approval.marker("c#1", comments, []))

  # The comment of each Event, as ObanUniqueJob writes it.
  defp texts(events), do: for(event <- events, do: event.text)

  test "a Story change has the key of the Story, with no time" do
    {facts, _comments} = approved()

    changed = %Card{
      @approved
      | body: Enum.at(@stories, 1),
        updated_at: "2026-12-05T10:00:00Z"
    }

    assert [%InputChanged{card: "c#1", key: "story:" <> digest}] =
             InputChanged.of("c#1", facts, Facts.put(facts, changed))

    refute digest =~ "@"
  end

  test "a reported change that is undone and done again gives no second Event" do
    {facts, comments} = approved()
    irreversible = %{@approved | labels: [@irreversible]}

    changed = Facts.put(facts, irreversible)
    assert [event] = InputChanged.of("c#1", facts, changed)
    comments = comments ++ texts([event])

    undone = changed |> Facts.put(@approved) |> read(comments)
    assert InputChanged.of("c#1", changed, undone) == []

    again = Facts.put(undone, irreversible)
    assert InputChanged.of("c#1", undone, again) == []
  end

  test "an empty start gives one Event for a change it did not report, and none for one it reported" do
    {facts, comments} = approved()
    story = %{@approved | body: Enum.at(@stories, 1)}
    [reported] = InputChanged.of("c#1", facts, Facts.put(facts, story))
    comments = comments ++ texts([reported])

    # Conductor was down while the Owner added the Irreversible label.
    empty =
      %{}
      |> Facts.put(%Conductor.Core.Facts.Column{card: "c#1", column: "Build"})
      |> Facts.put(%{story | labels: [@irreversible]})
      |> read(comments)

    assert [%InputChanged{key: "label:irreversible"}] = InputChanged.of("c#1", %{}, empty)
  end

  property "for any Facts and any reported keys, an empty start and a warm start give the same Events, and no reported key" do
    check all(
            story <- member_of(@stories),
            irreversible? <- boolean(),
            files <- list_of(member_of(@files), max_length: 3),
            reported <-
              list_of(member_of(["story:x", "label:irreversible", "locked_file:AGENTS.md"])),
            warm <- member_of([:none, :approved, :changed]),
            max_runs: 200
          ) do
      {facts, [approval]} = approved()
      labels = if irreversible?, do: [@irreversible], else: []
      card = %{@approved | body: story, labels: labels}

      pull_request = %PullRequest{
        card: "c#1",
        number: 1,
        head: "abc",
        ci: "pending",
        files: Enum.uniq(files)
      }

      markers =
        for key <- reported,
            do: "<!-- approved-input-changed input=story key=#{key} -->\nA change."

      now =
        facts
        |> Facts.put(card)
        |> Facts.put(pull_request)
        |> read([approval | markers])

      saved =
        case warm do
          :none -> %{}
          :approved -> facts
          :changed -> now
        end

      events = InputChanged.of("c#1", saved, now)
      assert events == InputChanged.of("c#1", %{}, now)
      assert Enum.all?(events, &(&1.key not in reported))
    end
  end
end
