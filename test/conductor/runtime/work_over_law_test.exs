defmodule Conductor.Runtime.WorkOverLawTest do
  # conductor#464: one rule says when a Card's work is over (Conductor.Core.Work.over/2), and the law ties its two
  # readers: the Stops give `session-not-ended` if and only if the Poller pass picks `stop_engineer` and that Command is
  # done (conductor#491: before its result is in, Conductor still ends the session). Before it, a Card
  # whose issue was closed in Build got `session-not-ended` and kept its Engineer for 16 hours (dendral-dashboard#237).
  # This file keeps the rule "An Engineer runs only for a Card whose work goes on", and the rule of conductor#541 "A
  # restart ends no Engineer whose Card's work goes on": a Card that the StateKeeper does not hold, as after a start
  # with no saved copy, gets no stop_engineer until the Board Sensor reads it from Gitea.
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Conductor.Core.Events.WorkEnded
  alias Conductor.Core.Facts.Engineer
  alias Conductor.Runtime.StateKeeper.CardMarks
  alias Conductor.Runtime.StateKeeper.WorkLaw

  # Any Card state: held by the StateKeeper or not, in any column or none, at any Stage, with its issue open, closed or
  # unknown, with or without a running Engineer in any state of its hooks.
  defp card_state do
    fixed_map(%{
      held?: boolean(),
      column: member_of([:none, nil, "Draft", "Build", "Review", "Done"]),
      stage: member_of([:draft, :build, :review, :done]),
      issue: member_of(["open", "closed", nil]),
      engineer?: boolean(),
      hook: member_of([nil, "Stop", "UserPromptSubmit", "PostToolUse", "Notification"]),
      ending?: boolean()
    })
  end

  # The law holds for each Card that the StateKeeper holds. The Stops of a Card that it does not hold are card
  # conductor#542: they still read such a Card as not open, while the pass ends its Engineer only after a Board read.
  property "the Stops give session-not-ended if and only if the pass picks stop_engineer, once it is done" do
    check all(state <- card_state(), max_runs: 500) do
      state = %{state | held?: true}

      assert WorkLaw.cause(state) == "session-not-ended" ==
               (WorkLaw.stops?(state) and state.ending?),
             inspect(state)
    end
  end

  # Dendral-Platform#805: a Card that the Owner moved to the Done column by hand, with no merge, at any Stage before
  # Done, with its issue open or closed.
  property "a Card in the Done column with no merge gets session-not-ended, and the pass stops its Engineer" do
    check all(
            state <- card_state(),
            stage <- member_of([:draft, :build, :review]),
            max_runs: 200
          ) do
      done = %{state | held?: true, engineer?: true, column: "Done", stage: stage, ending?: true}
      assert WorkLaw.cause(done) == "session-not-ended", inspect(done)
      assert WorkLaw.stops?(done), inspect(done)
    end
  end

  property "a Card whose work goes on keeps its Engineer at every pass" do
    check all(
            state <- card_state(),
            column <- member_of([:none, "Draft", "Build", "Review"]),
            stage <- member_of([:draft, :build, :review]),
            issue <- member_of(["open", nil]),
            max_runs: 500
          ) do
      going_on = %{
        state
        | held?: true,
          engineer?: true,
          column: column,
          stage: stage,
          issue: issue
      }

      refute WorkLaw.stops?(going_on), inspect(going_on)
    end
  end

  # conductor#541: the Engineers Sensor can send its Fact before the first Board read after a start.
  property "a Card that the StateKeeper does not hold keeps its Engineer at every pass" do
    check all(state <- card_state(), max_runs: 500) do
      refute WorkLaw.stops?(%{state | held?: false, engineer?: true}), inspect(state)
    end
  end

  property "an empty StateKeeper publishes no WorkEnded Event at any Engineers Fact" do
    check all(engineers <- list_of(engineer(), max_length: 6), max_runs: 300) do
      {cards, events} = CardMarks.mark_engineers(%{}, %{engineers: engineers}, %{})
      assert cards == %{}
      assert for(%WorkEnded{} = event <- events, do: event) == [], inspect(engineers)
    end
  end

  # A running session: of any Card, in any repo, or of no Card (nil), in any state of its hooks.
  defp engineer do
    gen all(
          card <-
            one_of([
              constant(nil),
              map(integer(1..9_999), &"conductor##{&1}"),
              constant("Dendral-Platform#805")
            ]),
          hook <- member_of([nil, "Stop", "UserPromptSubmit", "PostToolUse", "Notification"])
        ) do
      %Engineer{card: card, session: "card-#{card}", hook: hook, at: ~U[2026-12-18 15:00:00Z]}
    end
  end
end
