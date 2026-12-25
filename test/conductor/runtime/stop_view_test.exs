defmodule Conductor.Runtime.StopViewTest do
  # conductor#652: an Irreversible Card waits on the Owner until the Owner grants its merge. After the grant, the view
  # of its Stops counts it as reversible, so no `owner-decision` Stop holds it.
  use ExUnit.Case, async: true

  alias Conductor.Core.Facts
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

  # The view of the Card in Build with `labels`, whose approval marker gives `marker`.
  defp view(labels, marker) do
    facts =
      %{column: "Build"}
      |> Facts.put(%Card{card: @card, labels: labels})
      |> Facts.put(marker)

    StopView.of(@card, known(facts))
  end

  # The approval marker Fact of an approval with the Irreversible label, or with none.
  defp marker(irreversible, merge \\ []) do
    approval =
      Map.new([key: "approved:1", story: "s", irreversible: irreversible, named: []] ++ merge)

    %{card: @card, approval: approval, reported: [], moves: 1, irreversible: irreversible}
  end

  test "an Irreversible Card waits on the Owner until the Owner grants its merge" do
    label = ["change/irreversible"]
    assert %{irreversible?: true, label_off: nil} = view(label, marker(true))
    assert %{irreversible?: false, label_off: nil} = view(label, marker(true, merge: true))
    assert %{irreversible?: false, label_off: nil} = view([], marker(false))
  end

  # conductor#759: the view names the Card, so the text of its Stop says that the label went off.
  test "a Card whose Irreversible label went off waits on the Owner until the Owner grants its merge" do
    assert %{irreversible?: true, label_off: @card} = view([], marker(true))
    assert %{irreversible?: false, label_off: nil} = view([], marker(true, merge: true))
  end

  test "a Card with no Facts waits on no Owner" do
    assert %{irreversible?: false, label_off: nil} =
             StopView.of(@card, %{known(%{}) | cards: %{}})
  end
end
