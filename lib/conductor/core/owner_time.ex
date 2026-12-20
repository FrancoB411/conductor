defmodule Conductor.Core.OwnerTime do
  @moduledoc """
  The one form of a time that Conductor writes for a person (conductor#343): the time in the Owner's time zone, such as
  `2026-12-07 9:30 PM EST`, with the abbreviation of the zone at that date, so summer time reads `EDT`. The Delay
  email (`Conductor.Core.Stops.alert/1`) and the TechLead's to-do list (`Conductor.Core.ToDoReads`)
  use it. Stored times, fingerprints and the measures keep UTC.

  A day that a person reads also starts at midnight in the Owner's zone (conductor#417): `today/1` gives the Owner's
  date of a UTC time, and `start_of_day/1` gives the UTC time of the Owner's midnight on a date. The burn-down
  (`Conductor.Core.BurnDown`) and the daily and weekly Performance measures (`Conductor.Core.Measures`) count their
  days with them, so a page never shows tomorrow's date before the Owner's midnight. Times stay UTC; only the day
  boundary moves.

  The zone is `owner_time_zone` in config/config.exs, an IANA name such as `America/New_York`; another owner sets
  their own and builds Conductor again. Core reads it at compile time, so this module stays pure. The `tz` database
  (`config :elixir, :time_zone_database`) gives Elixir each zone.
  """

  alias Conductor.Core.ZoneDay

  @zone Application.compile_env!(:conductor, :owner_time_zone)

  @doc """
  The time `at` in the Owner's time zone, for a person to read.

      iex> Conductor.Core.OwnerTime.format(~U[2026-12-08 02:30:00Z])
      "2026-12-07 9:30 PM EST"
      iex> Conductor.Core.OwnerTime.format(~U[2026-07-01 13:00:00Z])
      "2026-07-01 9:00 AM EDT"
  """
  @spec format(DateTime.t()) :: String.t()
  def format(%DateTime{} = at) do
    at
    |> DateTime.shift_zone!(@zone)
    |> Calendar.strftime("%Y-%m-%d %-I:%M %p %Z")
  end

  @doc """
  The clock time of `at` in the Owner's time zone, with no date and no zone, for a time of today that a person reads at
  a glance, such as the ETA on a Lane card of the Progress page (conductor#427).

      iex> Conductor.Core.OwnerTime.clock(~U[2026-12-08 02:30:00Z])
      "9:30 PM"
  """
  @spec clock(DateTime.t()) :: String.t()
  def clock(%DateTime{} = at) do
    at
    |> DateTime.shift_zone!(@zone)
    |> Calendar.strftime("%-I:%M %p")
  end

  @doc """
  The Owner's date of the UTC time `at`: the date on the Owner's wall at that time.

      iex> Conductor.Core.OwnerTime.today(~U[2026-12-10 00:25:00Z])
      ~D[2026-12-09]
      iex> Conductor.Core.OwnerTime.today(~U[2026-12-10 05:00:00Z])
      ~D[2026-12-10]
  """
  @spec today(DateTime.t()) :: Date.t()
  def today(%DateTime{} = at), do: at |> DateTime.shift_zone!(@zone) |> DateTime.to_date()

  @doc """
  The hour of the UTC time `at` on the Owner's clock, from 0 at midnight to 23 (conductor#619). The Progress tray reads
  it for its axis, and for the night rule of "Cards merged per hour".

      iex> Conductor.Core.OwnerTime.hour(~U[2026-12-10 04:30:00Z])
      23
      iex> Conductor.Core.OwnerTime.hour(~U[2026-07-01 13:00:00Z])
      9
  """
  @spec hour(DateTime.t()) :: 0..23
  def hour(%DateTime{} = at), do: DateTime.shift_zone!(at, @zone).hour

  @doc """
  The UTC time of the Owner's midnight at the start of `date`: the first time of that date in the Owner's zone
  (`Conductor.Core.ZoneDay.start/2`, which handles a summer-time switch at midnight).

      iex> Conductor.Core.OwnerTime.start_of_day(~D[2026-12-09])
      ~U[2026-12-09 05:00:00Z]
      iex> Conductor.Core.OwnerTime.start_of_day(~D[2026-07-15])
      ~U[2026-07-15 04:00:00Z]
  """
  @spec start_of_day(Date.t()) :: DateTime.t()
  def start_of_day(%Date{} = date), do: ZoneDay.start(date, @zone)
end
