defmodule Conductor.Runtime.StateKeeper.WorkLaw do
  @moduledoc """
  The two sides of the law of conductor#464, for one Card state, through the code that each side runs:

  - `cause/1`: the Cause that the Stops give the Card at a Clock Fact (`StateKeeper.StopView.of/2`, then
    `Conductor.Core.Stops.changes/3`);
  - `stops?/1`: whether one Poller pass picks the Stop Command that ends the Card's Engineer (the `Engineers` Fact
    through `StateKeeper.CardMarks.mark_engineers/3`, then `Conductor.Core.CommandPicker.stop/1` of each `WorkEnded`).

  The law: the Stops give `session-not-ended` if and only if the pass picks `stop_engineer` and that Command is done
  (`ending?`, conductor#491): until its result is in, Conductor still ends the session, so no Stop starts. It holds for
  each Card that the StateKeeper holds; the pass ends no Engineer of a Card that it does not hold (conductor#541). The property
  test (`test/conductor/runtime/work_over_law_test.exs`) and the feature test of conductor#464 read it. Both reads are pure,
  so the law needs no running StateKeeper. It lives here, not in lib/ (docs/decisions/0016-no-test-helpers-in-lib.md).
  """

  alias Conductor.Core.CommandPicker
  alias Conductor.Core.Events.WorkEnded
  alias Conductor.Core.Facts.Card
  alias Conductor.Core.Facts.Engineer
  alias Conductor.Core.Stops
  alias Conductor.Runtime.StateKeeper.CardMarks
  alias Conductor.Runtime.StateKeeper.StopView

  @card "conductor#464"
  @now ~U[2026-12-14 21:00:00Z]

  @typedoc """
  One Card state: whether the StateKeeper holds the Card (`held?`), its column (`:none` for a Card with no `Column`
  Fact yet, nil for off the Board), its walk's Stage, the state of its issue (nil for a row saved before conductor#171),
  whether its Engineer runs, the hook of the Engineer's last state (nil for none), and whether the `stop_engineer`
  Command of the Card is done (`ending?`, conductor#491; false when the state does not name it).
  """
  @type state :: %{
          required(:held?) => boolean(),
          required(:column) => String.t() | nil | :none,
          required(:stage) => :draft | :build | :review | :done,
          required(:issue) => String.t() | nil,
          required(:engineer?) => boolean(),
          required(:hook) => String.t() | nil,
          optional(:ending?) => boolean()
        }

  @doc "The Cause of a new Stop of the Card of `state`, or nil when it gets none."
  @spec cause(state()) :: String.t() | nil
  def cause(state) do
    case Stops.changes(nil, StopView.of(@card, known(state)), @now) do
      [{:start, %{cause: cause}}] -> cause
      [] -> nil
    end
  end

  @doc "True when one Poller pass picks the Stop Command that ends the Engineer of the Card of `state`."
  @spec stops?(state()) :: boolean()
  def stops?(state) do
    {_cards, events} = CardMarks.mark_engineers(cards(state), %{engineers: engineers(state)}, %{})

    Enum.any?(
      for(%WorkEnded{} = event <- events, command <- CommandPicker.stop(event), do: command),
      &(&1.command == :stop_engineer and &1.card == @card and not Map.get(&1, :label_only, false))
    )
  end

  # What the StateKeeper knows at a Clock Fact, with no Stop open and nothing else that a later Rule reads.
  defp known(state),
    do: %{
      cards: cards(state),
      engineers: Map.new(engineers(state), &{&1.card, &1}),
      green: %{},
      unreported: %{},
      no_ci_started_after: 600,
      merge_budget: 600,
      errors: %{},
      refused: %{},
      answered: %{},
      acting: %{},
      ended: %{},
      waiting: [],
      started: %{},
      # The done stop_engineer asked the session to end a minute before the Clock Fact, and the newest Engineers Fact
      # came after it (conductor#545: the Stops read the ask from the job queue).
      done:
        if(Map.get(state, :ending?, false),
          do: %{@card => %{ending: DateTime.add(@now, -60)}},
          else: %{}
        ),
      engineers_at: @now
    }

  defp cards(%{held?: false}), do: %{}

  defp cards(state),
    do: %{
      @card => %{
        facts: facts(state),
        walk: %{stage: state.stage},
        results: %{},
        engineer?: state.engineer?,
        jobs?: false
      }
    }

  defp facts(%{column: :none, issue: issue}), do: %{card: %Card{card: @card, state: issue}}

  defp facts(%{column: column, issue: issue}),
    do: %{column: column, card: %Card{card: @card, state: issue}}

  defp engineers(%{engineer?: false}), do: []

  defp engineers(%{hook: hook}),
    do: [%Engineer{card: @card, session: "card-conductor-464", hook: hook, at: @now}]
end
