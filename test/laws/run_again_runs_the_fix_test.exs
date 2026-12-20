defmodule Conductor.Laws.RunAgainRunsTheFixTest do
  @moduledoc """
  The law `RunAgainRunsTheFix` (conductor#473), as a property over Card states: for every Card state that the
  generators of conductor#408 make, a request to run a Check again that is newer than that Check's saved result runs
  that Check's fix Command, at every Stage where the Check can stop the Card. The Lean law of the same name
  (`test/laws/support/command_picker_laws.ex`) proves the CommandPicker's part for every Event; this property checks
  the walk, its Events and the CommandPicker together.

  A Check can stop the Card at its own place in the walk, and `CodeReviewPassed` also at `ReviewNotFailed`, in Build:
  a failed review with fix tries left is that Check's result, which keeps the Card in Build (conductor#165).
  """

  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Conductor.Core.Events
  alias Conductor.Core.Events.CheckRanAgain
  alias Conductor.Core.Facts
  alias Conductor.Core.Facts.RunAgain
  alias Conductor.Core.Lifecycle
  alias Conductor.Core.Lifecycle.Checks.CodeReviewPassed
  alias Conductor.Core.Lifecycle.Checks.ReviewNotFailed
  alias Conductor.LawCases
  alias Conductor.Test.CoreGenerators

  # A time that no generated request or review names, so the request is newer than each saved result.
  @newer "2026-12-15T22:16:00Z"

  #   Scenario: Run again runs the fix
  #     Given any Card state, and a Check with a fix Command that stops the Card
  #     When the Owner or the TechLead asks to run that Check again
  #     Then the Events of the walk hold that Check's fix Command, keyed with the time of the request
  property "RunAgainRunsTheFix: a newer request to run a Check that stops the Card runs its fix" do
    check all(
            {card, facts, saved} <- CoreGenerators.history(),
            {before, saved} = Lifecycle.walk(card, facts, saved),
            max_runs: LawCases.max_runs(2_000)
          ) do
      for check <- stopping(before), do: assert_runs_fix(card, facts, saved, before, check)
    end
  end

  defp assert_runs_fix(card, facts, saved, before, check) do
    again = Facts.put(facts, %RunAgain{card: card, check: check, at: @newer})
    {walk, _results} = Lifecycle.walk(card, again, saved)
    events = Events.of_update(card, facts, again, before, walk)

    assert runs_fix?(events, check),
           "a request to run #{inspect(check)} again ran #{inspect(ran(events))} at #{inspect(before)}"
  end

  # Each Check with a fix Command that stops the walk `before` the request: the Check where the walk stops, and
  # CodeReviewPassed when the walk stops at ReviewNotFailed.
  defp stopping(%{check: ReviewNotFailed}), do: [ReviewNotFailed, CodeReviewPassed]
  defp stopping(%{check: check}), do: if(check.fix(), do: [check], else: [])
  defp stopping(_done), do: []

  # True when the CheckRanAgain Event holds the fix of `check`, keyed with the time of the request; or the Fresh Start
  # that replaces the tell of red CI, or of a stale Epic test, when CI failed on two or more commits (card-lifecycle.md,
  # "The Fresh Start").
  defp runs_fix?(events, check) do
    commands = ran(events)

    check.fix() in commands or
      (check.fix() in [:tell_engineer, :notify_engineer] and :fresh_start in commands)
  end

  defp ran(events),
    do:
      for(
        %CheckRanAgain{again: @newer, commands: commands} <- events,
        command <- commands,
        do: command.command
      )
end
