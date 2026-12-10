defmodule Conductor.Core.ZoneDay do
  @moduledoc """
  The first time of a date in a time zone, as a UTC time (conductor#417): the start of a day for
  `Conductor.Core.OwnerTime.start_of_day/1`. Midnight does not exist on each date of each zone. A summer-time switch
  that skips midnight, as America/Santiago does, starts the day at the first time after the gap; a switch that repeats
  midnight, as America/Havana does, starts it at the first of the two. America/New_York switches at 2 AM, so its
  midnight always exists, but Conductor does not assume that for another Owner's zone.
  """

  @utc "Etc/UTC"

  @doc """
  The UTC time at which `date` starts in `zone`.

      iex> Conductor.Core.ZoneDay.start(~D[2026-12-09], "America/New_York")
      ~U[2026-12-09 05:00:00Z]
      iex> Conductor.Core.ZoneDay.start(~D[2026-09-06], "America/Santiago")
      ~U[2026-09-06 04:00:00Z]
      iex> Conductor.Core.ZoneDay.start(~D[2026-11-01], "America/Havana")
      ~U[2026-11-01 04:00:00Z]
  """
  @spec start(Date.t(), String.t()) :: DateTime.t()
  def start(%Date{} = date, zone) do
    first =
      case DateTime.new(date, ~T[00:00:00], zone) do
        {:ok, midnight} -> midnight
        {:gap, _before, just_after} -> just_after
        {:ambiguous, first, _second} -> first
      end

    DateTime.shift_zone!(first, @utc)
  end
end
