defmodule Conductor.Core.WorkTest do
  # conductor#464: the one rule that says when a Card's work is over, and the pass that stops the Engineer of each
  # such Card, by each route.
  use ExUnit.Case, async: true

  alias Conductor.Core.CommandPicker
  alias Conductor.Core.Events.WorkEnded
  alias Conductor.Core.Facts.Card
  alias Conductor.Core.Facts.Engineer
  alias Conductor.Core.Reasons
  alias Conductor.Runtime.StateKeeper.CardMarks
  alias Conductor.Runtime.StateKeeper.WorkLaw

  doctest Conductor.Core.Work

  @card "conductor#464"
  @at ~U[2026-12-14 21:00:00Z]

  # Each route, as a Card state of the law (test/support/work_law.ex) whose Engineer runs.
  @routes %{
    "Done" => %{column: "Done", stage: :done, issue: "closed"},
    # Dendral-Platform#805: the Owner moved the Card to Done by hand, with no merge, so the walk stays in Review.
    "Done column with no merge" => %{column: "Done", stage: :review, issue: "open"},
    "Done column with no merge, issue closed" => %{
      column: "Done",
      stage: :review,
      issue: "closed"
    },
    "off the Board" => %{column: nil, stage: :build, issue: "open"},
    "closed in Draft" => %{column: "Draft", stage: :draft, issue: "closed"},
    "closed in Build" => %{column: "Build", stage: :build, issue: "closed"},
    "closed in Review" => %{column: "Review", stage: :review, issue: "closed"}
  }

  # conductor#491: the Stop session-not-ended starts once the stop_engineer that the pass picks is done.
  test "each route makes the pass pick stop_engineer" do
    for {route, fields} <- @routes do
      state = Map.merge(%{held?: true, engineer?: true, hook: "Stop"}, fields)
      assert WorkLaw.stops?(state), route
      assert WorkLaw.cause(state) == nil, route
      assert WorkLaw.cause(Map.put(state, :ending?, true)) == "session-not-ended", route
    end
  end

  # conductor#541: a Card that the StateKeeper does not hold is no route: the Board Sensor reads it from Gitea first.
  test "a Card that the StateKeeper does not hold makes the pass pick no stop_engineer" do
    state = %{
      held?: false,
      engineer?: true,
      hook: "Stop",
      column: "Build",
      stage: :build,
      issue: "open"
    }

    refute WorkLaw.stops?(state)
  end

  test "a Card whose work ended before Conductor started gets stop_engineer at the first pass" do
    # After a restart no Card's Engineer is marked: the first Engineers Fact finds it running.
    entry = %{
      facts: %{column: "Build", card: %Card{card: @card, state: "closed"}},
      walk: %{stage: :build},
      results: %{},
      engineer?: false,
      line_at: nil,
      behind?: false,
      jobs?: false
    }

    fact = %{engineers: [%Engineer{card: @card, session: "card-conductor-464", at: @at}]}
    {_cards, events} = CardMarks.mark_engineers(%{@card => entry}, fact)

    assert [%WorkEnded{card: @card, why: :closed, engineer?: true, found?: true} = event] = events

    assert CommandPicker.stop(event) == [
             %{command: :stop_engineer, card: @card, fingerprint: @card <> ":stop_engineer"}
           ]

    assert Reasons.of(%{command: :stop_engineer, card: @card}, event) =~
             "found it running after its work ended, as the Card's issue is closed"
  end

  test "each pass gives the Event again while the Engineer runs, and none once it stopped" do
    entry = %{
      facts: %{column: nil},
      walk: %{stage: :build},
      results: %{},
      engineer?: true,
      line_at: nil,
      behind?: false,
      jobs?: false
    }

    running = %{engineers: [%Engineer{card: @card, session: "card-conductor-464", at: @at}]}
    {cards, first} = CardMarks.mark_engineers(%{@card => entry}, running)
    {cards, second} = CardMarks.mark_engineers(cards, running)
    {_cards, stopped} = CardMarks.mark_engineers(cards, %{engineers: []})

    assert [%WorkEnded{why: :off_board}] = first
    assert first == second
    assert stopped == []
  end

  test "a session whose name names no Card gets no Event" do
    fact = %{engineers: [%Engineer{card: nil, session: "card-odd", at: @at}]}
    assert {%{}, []} = CardMarks.mark_engineers(%{}, fact)
  end
end
