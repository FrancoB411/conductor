defmodule Conductor.Runtime.WorkOverLawTest do
  # conductor#464: one rule says when a Card's work is over (Conductor.Core.Work.over/2), and the law ties its two
  # readers: the Stops give `session-not-ended` if and only if the Poller pass picks `stop_engineer`. Before it, a Card
  # whose issue was closed in Build got `session-not-ended` and kept its Engineer for 16 hours (dendral-dashboard#237).
  # This file keeps the rule "An Engineer runs only for a Card whose work goes on".
  use ExUnit.Case, async: true
  use ExUnitProperties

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
      hook: member_of([nil, "Stop", "UserPromptSubmit", "PostToolUse", "Notification"])
    })
  end

  property "the Stops give session-not-ended if and only if the pass picks stop_engineer" do
    check all(state <- card_state(), max_runs: 500) do
      assert WorkLaw.cause(state) == "session-not-ended" ==
               WorkLaw.stops?(state),
             inspect(state)
    end
  end

  property "a Card whose work goes on keeps its Engineer at every pass" do
    check all(
            state <- card_state(),
            column <- member_of([:none, "Draft", "Build", "Review", "Done"]),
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
end
