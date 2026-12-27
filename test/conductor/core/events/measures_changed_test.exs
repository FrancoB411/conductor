defmodule Conductor.Core.Events.MeasuresChangedTest do
  @moduledoc "`Measures.changed/2` gives one MeasuresChanged for each new today Fact of the Measures Sensor (conductor#582)."

  use ExUnit.Case, async: true

  alias Conductor.Core.Events.MeasuresChanged
  alias Conductor.Core.Facts.MeasureInputs
  alias Conductor.Core.Measures

  @today %MeasureInputs{
    period: "2026-12-07",
    from: ~U[2026-12-07 05:00:00Z],
    to: ~U[2026-12-07 15:00:00Z],
    merges: [
      %{
        card: "conductor#1",
        merged_at: ~U[2026-12-07 14:00:00Z],
        commit: "abc",
        ci: "success",
        jobs: %{}
      }
    ],
    owner_messages: []
  }

  test "the first today Fact, a new merge, a new Owner line and a new day each give one Event" do
    merge = %{
      card: "conductor#2",
      merged_at: ~U[2026-12-07 15:05:00Z],
      commit: "def",
      ci: nil,
      jobs: %{}
    }

    assert [%MeasuresChanged{period: "2026-12-07"}] = Measures.changed(nil, @today)

    assert [%MeasuresChanged{}] =
             Measures.changed(@today, %{@today | merges: [merge | @today.merges]})

    assert [%MeasuresChanged{}] =
             Measures.changed(@today, %{@today | owner_messages: [~U[2026-12-07 15:01:00Z]]})

    assert [%MeasuresChanged{period: "2026-12-08"}] =
             Measures.changed(@today, %{@today | period: "2026-12-08", merges: []})
  end

  # conductor#671: the change failure rate reads the result of the nightly run, so an open page shows it.
  test "a new result of the nightly run on a merge gives one Event" do
    [merge] = @today.merges
    red = %{merge | ci: "failure", jobs: %{"PR QA / laws (push)" => :failed}}
    assert [%MeasuresChanged{}] = Measures.changed(@today, %{@today | merges: [red]})
  end

  # conductor#596: an open page shows the rule breaks of each new text.
  test "a new text of a session gives one Event" do
    assert [%MeasuresChanged{}] =
             Measures.changed(@today, %{@today | texts: [{~U[2026-12-07 15:01:00Z], 4, 1}]})
  end

  test "a later read of the same merges and Owner lines, and no today Fact, give no Event" do
    assert [] = Measures.changed(@today, %{@today | to: ~U[2026-12-07 15:10:00Z]})
    assert [] = Measures.changed(@today, nil)
  end

  # Each load of the Progress page records a page load (conductor#611). An Event for it would make each open page load
  # again at each read of the Sensor, without end, so the tray shows the new page loads at the next load of the page.
  test "a new page load gives no Event" do
    loads = [{~U[2026-12-07 15:00:00Z], 0.2}]

    assert [] = Measures.changed(@today, %{@today | page_loads: loads})

    assert [] =
             Measures.changed(%{@today | page_loads: loads}, %{@today | page_loads: :not_measured})
  end
end
