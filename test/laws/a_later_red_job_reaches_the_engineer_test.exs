defmodule Conductor.Laws.ALaterRedJobReachesTheEngineerTest do
  @moduledoc """
  The law `ALaterRedJobReachesTheEngineer` (conductor#737), as a property over Card states: when each failed job of the
  red newest commit named an Owner step, and a job that names none fails later on the same commit, the Events of that
  read give the Engineer its prompt, or the Fresh Start that replaces it. The walk stops at `CIGreen` on the same commit
  before and after the later job, so only the failed jobs of the `PullRequest` Fact tell the two reads apart. The
  property checks the failed jobs, the walk, its Events and the CommandPicker together.
  """

  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Conductor.Core.CommandPicker
  alias Conductor.Core.Events
  alias Conductor.Core.Facts
  alias Conductor.Core.Facts.Column
  alias Conductor.Core.Facts.PullRequest
  alias Conductor.Core.Lifecycle
  alias Conductor.LawCases
  alias Conductor.Test.CoreGenerators

  @owner %{name: "PR rules / pr-rules", owner_step: "OWNER STEP: make review-writes PR=954"}
  @test_job %{name: "PR QA / test", owner_step: nil}

  #   Scenario: A test fails after the job with the Owner step
  #     Given any Card in Build whose red newest commit has only failed jobs that name an Owner step
  #     When a job with no Owner step fails on the same commit
  #     Then the CommandPicker tells the Engineer, or gives it a Fresh Start
  property "ALaterRedJobReachesTheEngineer: a red job with no Owner step reaches the Engineer" do
    check all(
            ready <- CoreGenerators.ready(),
            ci <- member_of(["failure", "error"]),
            older <- list_of(member_of(["old-1", "old-2"]), max_length: 2),
            owners <- list_of(constant(@owner), min_length: 1, max_length: 3),
            jobs <- map(constant([@test_job | owners]), &Enum.shuffle/1),
            max_runs: LawCases.max_runs(2_000)
          ) do
      card = CoreGenerators.card()
      facts = Enum.reduce(ready, %{}, &Facts.put(&2, &1))
      %{head: head} = facts.pull_request
      red = %{facts.pull_request | ci: ci, failed: Enum.uniq(older) ++ [head]}
      facts = Facts.put(facts, %Column{card: card, column: "Build"})
      before = Facts.put(facts, PullRequest.with_failed_jobs(red, owners))
      later = Facts.put(facts, PullRequest.with_failed_jobs(red, jobs))
      {walk, results} = Lifecycle.walk(card, before, %{})
      {next, _results} = Lifecycle.walk(card, later, results)
      seen = inspect({before, later, walk, next})

      assert told(Events.of_update(card, %{}, before, nil, walk)) == [], seen
      assert [_command] = told(Events.of_update(card, before, later, walk, next)), seen
      # The next read of the same jobs tells nobody again.
      assert told(Events.of_update(card, later, later, next, next)) == [], seen
    end
  end

  # The Commands of the Events that reach the Engineer of a red CI.
  defp told(events),
    do:
      for(
        event <- events,
        %{command: command} <- CommandPicker.pick(event),
        command in [:tell_engineer, :fresh_start],
        do: command
      )
end
