defmodule Conductor.Laws.EveryWorkEndDeletesTheUserTest do
  @moduledoc """
  The law of conductor#478: each Card's Linux user lives only while its Card works (`ClaudeCode.Clone`, Remover). So
  every `WorkEnded` Event, whatever its route and whether the Card's Engineer runs, gives the one end Command, which
  ends the Engineer when it runs and then deletes the Card's user. Before it, an Event of a Card whose Engineer had
  ended first gave no Command, and the user stayed (card-dendral-dashboard-237, card-dendral-platform-805).

  `CommandPicker.stop/1` is outside `pick/1`, so Lynx does not translate it, and Lean checks no proof of this law: the
  property test is the law. The default `mix test` runs it.
  """

  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Conductor.Core.CommandPicker
  alias Conductor.Core.Events.WorkEnded
  alias Conductor.LawCases

  # Any `WorkEnded`: any Card, by any route, with or without a running Engineer, at the end or found running later.
  defp work_ended do
    gen all(
          repo <- string(:alphanumeric, min_length: 1, max_length: 12),
          number <- positive_integer(),
          why <- member_of([:done, :off_board, :closed, :not_open]),
          engineer? <- boolean(),
          found? <- boolean()
        ) do
      %WorkEnded{card: "#{repo}##{number}", why: why, engineer?: engineer?, found?: found?}
    end
  end

  property "every WorkEnded gives the one end Command, which deletes the Card's user" do
    check all(%WorkEnded{card: card} = event <- work_ended(), max_runs: LawCases.max_runs(500)) do
      assert CommandPicker.stop(event) == [
               %{command: :stop_engineer, card: card, fingerprint: card <> ":stop_engineer"}
             ],
             inspect(event)
    end
  end
end
