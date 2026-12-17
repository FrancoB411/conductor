defmodule Conductor.Laws.StopsTest do
  @moduledoc """
  The laws of the Stops (conductor#491), as a property over Card states and Command results:

  - No Stop contradicts a finished Command: a pull request that Conductor merged starts no `merge-not-run`,
    `owner-decision` or `no-reason` Stop in Review, and a session that no `stop_engineer` asked to end yet starts no
    `session-not-ended` Stop.
  - An unread Fact never gives a Stop that says "nothing to wait on": an unknown Build queue, or required checks of an
    older commit than the pull request's head, start no `no-reason` Stop.

  The property runs the whole path of a Clock Fact: the runs of the Commands go through
  `StateKeeper.StopView.keep_done/2`, an `Engineers` Fact after them through `StateKeeper.StopView.seen_running/2`, the
  view through `StateKeeper.StopView.of/2`, and the changes through
  `Conductor.Core.Stops.changes/3`, with each open Stop or none. The Lean laws of the same names
  (`test/laws/support/stops_laws.ex`) prove the last step of the Rules, `Conductor.Core.Stops.Known.cause/2`, for every
  input. The laws job runs the Lean tests (`MIX_ENV=laws mix test --only laws`); the default `mix test` runs the
  property.
  """

  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Conductor.Core.Facts.Engineer
  alias Conductor.Core.Facts.PullRequest
  alias Conductor.Core.Facts.RequiredChecks
  alias Conductor.Core.Stops
  alias Conductor.Laws
  alias Conductor.Runtime.StateKeeper.StopView

  @card "conductor#491"
  @now ~U[2026-12-16 17:06:52Z]
  @green ~U[2026-12-16 16:56:51Z]

  @causes ~w(owner-decision guard-refused blocked spec-invalid pull-request-unlinked ci-running ci-failed merge-not-run session-not-ended conductor-error engineer-waiting engineer-not-started no-reason)

  #   Scenario: A merge that Conductor ran gives no merge-not-run Stop
  #   Scenario: An unread Build queue starts no Stop
  #   Scenario: A required-checks Fact of an older commit is unknown
  property "no Stop contradicts a finished Command, and an unread Fact never says nothing to wait on" do
    check all(
            state <- card_state(),
            runs <- list_of(run(), max_length: 4),
            seen? <- boolean(),
            open <- member_of([nil | @causes]),
            max_runs: 2_000
          ) do
      done =
        Enum.reduce(runs, %{}, fn run, done -> done |> StopView.keep_done(run, nil) |> elem(0) end)

      # An Engineers Fact after the runs, or none yet.
      done = if seen?, do: StopView.seen_running(done, Map.values(engineers(state))), else: done

      view = StopView.of(@card, known(state, done))

      started =
        for {:start, %{cause: cause}} <- Stops.changes(open_stop(open), view, @now), do: cause

      if merged?(runs, state) and state.stage == :review,
        do:
          assert(
            started -- ~w(merge-not-run owner-decision no-reason) == started,
            inspect({state, runs})
          )

      if not (ending?(runs) and seen?),
        do: refute("session-not-ended" in started, inspect({state, runs}))

      if state.waiting == :unknown or stale?(state),
        do: refute("no-reason" in started, inspect({state, runs}))
    end
  end

  # Unit: the Lean proofs of the laws of the Stops hold, and a copy of `Known.cause/2` that gives `session-not-ended`
  # before the stop_engineer is done fails the law NoStopContradictsAFinishedCommand only.
  @tag :laws
  @tag timeout: 600_000
  test "a copy of the Stops that breaks one law fails that law only" do
    assert {:error, failed} =
             Laws.verify_broken(
               ~s[def cause("session-not-ended", _view), do: nil],
               ~s[def cause("session-not-ended", _view), do: "session-not-ended"],
               "conductor/core/stops/known.ex"
             )

    assert Map.keys(failed) == [:no_stop_contradicts_a_finished_command]
  end

  # Unit: a copy of `Known.named/2` that keeps no-reason within the acting budget fails the law NoStateFallsToNoReason
  # only (conductor#492).
  @tag :laws
  @tag timeout: 600_000
  test "a copy of the Stops that keeps no-reason fails the law NoStateFallsToNoReason only" do
    assert {:error, failed} =
             Laws.verify_broken(
               ~s[def named("no-reason", false), do: nil],
               ~s[def named("no-reason", false), do: "no-reason"],
               "conductor/core/stops/known.ex"
             )

    assert Map.keys(failed) == [:no_state_falls_to_no_reason]
  end

  # One Card state: its Stage, its pull request's head, CI and the commit of its required checks, its Engineer, the
  # newest Build queue (`:unknown` before the first one), whether its work is over, and its green CI in Review.
  defp card_state do
    fixed_map(%{
      stage: member_of([:draft, :build, :review, :done]),
      head: member_of([nil, "head-2"]),
      ci: member_of([nil, "pending", "success", "failure"]),
      checks: member_of([nil, "head-1", "head-2"]),
      hook: member_of([:none, nil, "Stop", "UserPromptSubmit", "Notification"]),
      waiting: member_of([:unknown, [], [@card]]),
      closed?: boolean(),
      green?: boolean()
    })
  end

  # One run of a Command that ObanUniqueJob logs, with its result.
  defp run do
    gen all(
          command <-
            member_of(~w(merge_pull_request stop_engineer start_engineer move_card review_code)),
          result <- member_of(["done", "failed: :timeout", "done: :branch_updated"]),
          head <- member_of(["head-1", "head-2"]),
          label_only <- boolean()
        ) do
      args = %{"head" => head, "column" => "Build"}
      args = if label_only, do: Map.put(args, "label_only", true), else: args
      %{card: @card, command: command, reason: "A law runs it.", result: result, args: args}
    end
  end

  # What the StateKeeper knows at the Clock Fact, as `StateKeeper.StopRecorder` gives it to the view.
  defp known(state, done),
    do: %{
      cards: %{@card => %{facts: facts(state), walk: %{stage: state.stage}}},
      engineers: engineers(state),
      green: if(state.green?, do: %{@card => @green}, else: %{}),
      unreported: %{},
      merge_budget: 600,
      errors: %{},
      refused: %{},
      answered: %{},
      acting: %{},
      ended: %{},
      waiting: state.waiting,
      starting: %{},
      done: done
    }

  defp facts(state) do
    column = %{draft: "Draft", build: "Build", review: "Review", done: "Done"}[state.stage]

    card = %Conductor.Core.Facts.Card{
      card: @card,
      state: if(state.closed?, do: "closed", else: "open")
    }

    facts = %{column: column, card: card}
    facts = if state.head, do: Map.put(facts, :pull_request, pull_request(state)), else: facts

    if state.checks,
      do:
        Map.put(facts, :required_checks, %RequiredChecks{
          card: @card,
          commit: state.checks,
          required: ["ci"]
        }),
      else: facts
  end

  defp pull_request(state),
    do: %PullRequest{card: @card, number: 12, head: state.head, ci: state.ci, merged: false}

  defp engineers(%{hook: :none}), do: %{}

  defp engineers(%{hook: hook}),
    do: %{@card => %Engineer{card: @card, session: "card-conductor-491", hook: hook, at: @green}}

  defp open_stop(nil), do: nil
  defp open_stop(cause), do: %{cause: cause, began_at: @green}

  # True when one of `runs` merged the head of the Card's pull request.
  defp merged?(runs, state), do: state.head != nil and Enum.any?(runs, &merges?(&1, state.head))

  defp merges?(%{command: "merge_pull_request", result: "done", args: %{"head" => head}}, head),
    do: true

  defp merges?(_run, _head), do: false

  # True when the newest stop_engineer that is done, and not label_only, asked the session to end after the newest
  # start.
  defp ending?(runs) do
    runs
    |> Enum.filter(&(&1.result == "done"))
    |> Enum.reduce(false, fn
      %{command: "stop_engineer", args: %{"label_only" => true}}, ending -> ending
      %{command: "stop_engineer"}, _ending -> true
      %{command: "start_engineer"}, _ending -> false
      _run, ending -> ending
    end)
  end

  # True when the required checks of a Card in Build name an older commit than its open pull request's head.
  defp stale?(state),
    do: state.stage == :build and state.head != nil and state.checks not in [nil, state.head]
end
