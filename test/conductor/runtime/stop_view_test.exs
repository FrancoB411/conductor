defmodule Conductor.Runtime.StopViewTest do
  # conductor#652: an Irreversible Card waits on the Owner until the Owner grants its merge. After the grant, the view
  # of its Stops counts it as reversible, so no `owner-decision` Stop holds it.
  use ExUnit.Case, async: true

  alias Conductor.Core.Facts.Card
  alias Conductor.Runtime.StateKeeper.StopView

  @card "c#1"

  # What the StateKeeper knows of one Card whose Facts are `facts`, and of nothing else.
  defp known(facts),
    do: %{
      cards: %{@card => %{facts: facts}},
      engineers: %{},
      engineers_at: nil,
      green: %{},
      merge_budget: 600,
      unreported: %{},
      no_ci_started_after: 600,
      errors: %{},
      acting: %{},
      ended: %{},
      waiting: [],
      queued: %{},
      places: %{},
      started: %{}
    }

  defp irreversible?(facts), do: StopView.of(@card, known(facts)).irreversible?

  test "an Irreversible Card waits on the Owner until the Owner grants its merge" do
    card = %Card{card: @card, labels: ["change/irreversible"]}
    approved = %{key: "approved:1", story: "s", irreversible: true, named: []}

    assert irreversible?(%{card: card, approved: approved})
    refute irreversible?(%{card: card, approved: Map.put(approved, :merge, true)})
    refute irreversible?(%{card: %Card{card: @card, labels: []}, approved: approved})
  end
end
