defmodule Conductor.Core.BurnDown do
  @moduledoc """
  The daily burn-down of the roadmap milestone, as pure functions (conductor#182): one row for each day of the Owner's
  time zone (`Conductor.Core.OwnerTime.today/1`, conductor#417) with the count of the milestone's Cards, `total`,
  `closed` and `open`. The count comes from the milestone of the newest `Dependencies` Fact, which the GitHost Sensor
  reads (conductor#302), so no person types a row.

  The StateKeeper saves the row of a day at the first Clock Fact of that day that comes after a `Dependencies` Fact
  (`due?/2`). A day with no Clock Fact, such as a day on which Conductor did not run, gets no row: no row fills a
  missed day. Each save deletes the rows older than the day and the 29 days before it (`oldest_kept/1`), so the table
  holds 30 rows or fewer.
  """

  alias Conductor.Core.OwnerTime

  # The days that the table keeps: the day of the newest row and the days before it.
  @keep_days 30

  @typedoc "One day of the burn-down: the Owner's day and the count of the milestone's Cards."
  @type row :: %{
          day: Date.t(),
          total: non_neg_integer(),
          closed: non_neg_integer(),
          open: non_neg_integer()
        }

  @doc """
  The row of the Owner's day of `now` from `milestone`, the milestone of a `Dependencies` Fact. At 7:25 PM EST on
  Dec 9, 00:25 UTC on Dec 10, the day is Dec 9.

      iex> Conductor.Core.BurnDown.row(%{title: "Feature parity", open: 33, closed: 2}, ~U[2026-12-07 15:00:00Z])
      %{day: ~D[2026-12-07], total: 35, closed: 2, open: 33}
      iex> Conductor.Core.BurnDown.row(%{title: "Feature parity", open: 33, closed: 2}, ~U[2026-12-10 00:25:00Z])
      %{day: ~D[2026-12-09], total: 35, closed: 2, open: 33}
  """
  @spec row(%{open: non_neg_integer(), closed: non_neg_integer()}, DateTime.t()) :: row()
  def row(%{open: open, closed: closed}, now),
    do: %{day: OwnerTime.today(now), total: open + closed, closed: closed, open: open}

  @doc "True when the Owner's day of `now` has no count yet: `counted_on` is the day of the last count, or nil for none."
  @spec due?(Date.t() | nil, DateTime.t()) :: boolean()
  def due?(counted_on, now), do: counted_on != OwnerTime.today(now)

  @doc "The oldest day that the table keeps when it saves the row of `day`: older rows go."
  @spec oldest_kept(Date.t()) :: Date.t()
  def oldest_kept(day), do: Date.add(day, -(@keep_days - 1))
end
