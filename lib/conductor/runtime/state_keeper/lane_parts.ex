defmodule Conductor.Runtime.StateKeeper.LaneParts do
  @moduledoc """
  The helper of `StateKeeper.ProgressView` that adds to each lane the parts of its Lane card on the Progress page
  (conductor#427; `ConductorWeb.LaneComponents`):

  - `pill`: the word and the kind of the pill of its state (`Conductor.Core.Stops.pill/1`);
  - `total`: its seconds since the start of its first Stop, or of its state when it has none;
  - `eta`: the clock time in the Owner's zone at which its open Stop spends its time budget
    (`Conductor.Core.OwnerTime.clock/1`), nil while it works or when its Cause has no budget;
  - `summary`: the first paragraph of its Card's "Now We Can" (`Conductor.Core.CardSpec.summary/1`), nil for none;
  - `pr`: the number of its pull request, nil for none.
  """

  alias Conductor.Core.CardSpec
  alias Conductor.Core.OwnerTime
  alias Conductor.Core.Stops

  @doc """
  `lane` with the parts of its Lane card, from `stops`, the Stops of its Card (nil for none), and `facts`, the Facts of
  its Card, at `now`.
  """
  @spec add(map(), [map()] | nil, map(), DateTime.t()) :: map()
  def add(lane, stops, facts, now) do
    first = Enum.map(stops || [], & &1.began_at) ++ List.wrap(lane.since)

    Map.merge(lane, %{
      pill: Stops.pill(lane.cause || :working),
      total: total(first, now),
      eta: eta(lane, now),
      summary: facts |> Map.get(:card) |> summary(),
      pr: get_in(facts, [:pull_request, Access.key(:number)])
    })
  end

  defp total([], _now), do: nil
  defp total(times, now), do: max(DateTime.diff(now, Enum.min(times, DateTime)), 0)

  # The time at which the open Stop spends its time budget; nil while the Card works or its Cause has no budget.
  defp eta(%{cause: nil}, _now), do: nil

  defp eta(%{cause: cause, since: since}, now) do
    case Stops.time_left(%{cause: cause, began_at: since}, now) do
      nil -> nil
      left -> now |> DateTime.add(left) |> OwnerTime.clock()
    end
  end

  defp summary(%{body: body}) when is_binary(body), do: CardSpec.summary(body)
  defp summary(_card), do: nil
end
