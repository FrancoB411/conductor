defmodule Conductor.Core.PunchList do
  @moduledoc """
  The Punch list of the Stops, as a pure function (conductor#94): each Cause once, with the total time of its Stops, its
  count of Stops and its 3 longest Cards, the most total time first. An open Stop counts to `now`. The TechLead reads it
  through the API (`Conductor.Inputs.API.Queries.PunchList`) and names the hotspots to fix.

  The StateKeeper gives the Stops of its `stops` table, which keeps each Stop for 56 days after its end
  (`Conductor.Runtime.Storage.Stop`), so the list covers those days.
  """

  @typedoc "One Stop that the list reads: its Card, its Cause, its start, and its end (nil while it is open)."
  @type stop :: %{
          required(:card) => String.t(),
          required(:cause) => String.t(),
          required(:began_at) => DateTime.t(),
          required(:ended_at) => DateTime.t() | nil,
          optional(atom()) => term()
        }

  @typedoc "One Cause of the list: its total seconds, its count of Stops, and its 3 longest Cards with their seconds."
  @type entry :: %{
          cause: String.t(),
          seconds: non_neg_integer(),
          stops: pos_integer(),
          cards: [%{card: String.t(), seconds: non_neg_integer()}]
        }

  # The Cards that each Cause names.
  @longest 3

  @doc """
  The Punch list of `stops` at `now`: each Cause once, the most total seconds first, and by name on a tie. The seconds
  of a Card are the total of its Stops of that Cause.

      iex> Conductor.Core.PunchList.rank(
      ...>   [
      ...>     %{card: "c#1", cause: "ci-failed", began_at: ~U[2026-12-01 10:00:00Z], ended_at: ~U[2026-12-01 10:10:00Z]},
      ...>     %{card: "c#2", cause: "owner-decision", began_at: ~U[2026-12-01 10:00:00Z], ended_at: nil}
      ...>   ],
      ...>   ~U[2026-12-01 11:00:00Z]
      ...> )
      [
        %{cause: "owner-decision", seconds: 3600, stops: 1, cards: [%{card: "c#2", seconds: 3600}]},
        %{cause: "ci-failed", seconds: 600, stops: 1, cards: [%{card: "c#1", seconds: 600}]}
      ]
  """
  @spec rank([stop()], DateTime.t()) :: [entry()]
  def rank(stops, now) do
    stops
    |> Enum.group_by(& &1.cause)
    |> Enum.map(fn {cause, of_cause} -> entry(cause, of_cause, now) end)
    |> Enum.sort_by(&{-&1.seconds, &1.cause})
  end

  defp entry(cause, stops, now) do
    cards =
      stops
      |> Enum.group_by(& &1.card, &seconds(&1, now))
      |> Enum.map(fn {card, times} -> %{card: card, seconds: Enum.sum(times)} end)
      |> Enum.sort_by(&{-&1.seconds, &1.card})

    %{
      cause: cause,
      seconds: Enum.sum(for card <- cards, do: card.seconds),
      stops: length(stops),
      cards: Enum.take(cards, @longest)
    }
  end

  # The seconds of one Stop: to its end, or to `now` while it is open; never below 0.
  defp seconds(%{began_at: began_at, ended_at: ended_at}, now),
    do: max(DateTime.diff(ended_at || now, began_at), 0)
end
