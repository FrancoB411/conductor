defmodule Conductor.Laws.EngineerEndIsALevelTest do
  @moduledoc """
  The law of conductor#538: the end of an Engineer is a level, not a change. For any Card state, the `EngineerEnded`
  Event (`Conductor.Core.Events.EngineerEnded.of/4`) reads only the Card's Facts, its walk, whether its Engineer runs
  and whether a Command of it is in flight. So the same state gives the same Event at each Poller pass and after a
  restart, and the CommandPicker (`unlabel/1`) gives the same removal of the `Building` label, with one fingerprint for
  each change of the Card's issue: ObanUniqueJob runs it once.

  `CommandPicker.unlabel/1` is outside `pick/1`, so Lynx does not translate it, and Lean checks no proof of this law:
  the property test is the law. The default `mix test` runs it.
  """

  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Conductor.Core.CommandPicker
  alias Conductor.Core.Events.EngineerEnded
  alias Conductor.Core.Facts.Card
  alias Conductor.Core.Work
  alias Conductor.LawCases

  # Any Card state: its column, the state and the newest change of its issue, its Stage, whether its Engineer runs and
  # whether a Command of it is in flight.
  defp card_state do
    gen all(
          number <- positive_integer(),
          facts <- facts("conductor##{number}"),
          stage <- member_of([:build, :review, :done]),
          running? <- boolean(),
          acting? <- boolean()
        ) do
      %{
        card: "conductor##{number}",
        facts: facts,
        walk: %{stage: stage},
        running?: running?,
        acting?: acting?
      }
    end
  end

  # The column of the Card and its issue, as the Board and GitHost Sensors read them.
  defp facts(card) do
    gen all(
          column <- member_of(["Draft", "Ready", "Build", "Review", "Done", nil]),
          issue <- member_of(["open", "closed", nil]),
          updated_at <- one_of([constant(nil), map(positive_integer(), &Integer.to_string/1)])
        ) do
      %{column: column, card: %Card{card: card, state: issue, updated_at: updated_at}}
    end
  end

  defp events(state),
    do: EngineerEnded.of(state.card, {state.facts, state.walk}, state.running?, state.acting?)

  property "a Card gets one removal of its label for each change of its issue exactly when its work goes on in Build or Review with no Engineer and no Command in flight" do
    check all(state <- card_state(), max_runs: LawCases.max_runs(500)) do
      bare? =
        state.facts.column in ["Build", "Review"] and not Work.over?(state.facts, state.walk) and
          not state.running? and not state.acting?

      commands = Enum.flat_map(events(state), &CommandPicker.unlabel/1)

      if bare? do
        assert [%{command: :stop_engineer, label_only: true, fingerprint: fingerprint}] =
                 commands,
               inspect(state)

        assert fingerprint ==
                 state.card <> ":engineer-ended:" <> (state.facts.card.updated_at || "no-read")
      else
        assert commands == [], inspect(state)
      end

      # A level: the next pass, or a restart, with the same state picks the same Commands.
      assert Enum.flat_map(events(state), &CommandPicker.unlabel/1) == commands
    end
  end
end
