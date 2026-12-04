defmodule Conductor.Core.ToDo do
  @moduledoc """
  One to-do list mechanism, filtered by Role (conductor#83). The function is pure: the StateKeeper reads the open Stops
  and the time of the last Clock Fact, and the to-do Query of the API serves the list.

  - **The Owner's list holds only Delays:** the open Stops that passed their time budget (`delayed_at`). Each Delay
    means that the Owner must act, or that Conductor has a bug. The oldest comes first.
  - **The TechLead's list holds the Waits under their budget:** the open Stops that are not Delays yet, so the TechLead
    can end them before they become Delays. The one with the least time left comes first; a Stop with no budget
    (`session-not-ended`) comes last.

  A Card has at most one open Stop (a unique index of the `stops` table), so each list holds a Card once at most, and
  the Owner's list holds at most one Delay for each Card.
  """

  alias Conductor.Core.Stops

  @typedoc "The Role whose list to give."
  @type role :: :owner | :tech_lead

  @typedoc """
  One item of a list: the Card, the Cause of its Stop and its words, the start of the Stop, the time it became a
  Delay (nil for a Wait), and the seconds left of its time budget (nil for no budget, below 0 for a Delay).
  """
  @type item :: %{
          card: String.t(),
          cause: String.t(),
          waits_on: String.t(),
          since: DateTime.t(),
          delayed_at: DateTime.t() | nil,
          time_left: integer() | nil
        }

  @doc "The to-do list of `role` from `open`, the open Stops, at `now`."
  @spec for_role([Stops.open()], role(), DateTime.t()) :: [item()]
  def for_role(open, :owner, now) do
    open
    |> Enum.filter(&delayed?/1)
    |> Enum.sort_by(& &1.began_at, DateTime)
    |> items(now)
  end

  def for_role(open, :tech_lead, now) do
    open
    |> Enum.reject(&delayed?/1)
    |> items(now)
    |> Enum.sort_by(&{&1.time_left == nil, &1.time_left})
  end

  defp delayed?(stop), do: Map.get(stop, :delayed_at) != nil

  defp items(stops, now) do
    for stop <- stops,
        do: %{
          card: stop.card,
          cause: stop.cause,
          waits_on: Stops.words(stop.cause),
          since: stop.began_at,
          delayed_at: Map.get(stop, :delayed_at),
          time_left: Stops.time_left(stop, now)
        }
  end
end
