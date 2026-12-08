defmodule Conductor.Core.OwnerTime do
  @moduledoc """
  The one form of a time that Conductor writes for a person (conductor#343): the time in the Owner's time zone, such as
  `2026-12-07 9:30 PM EST`, with the abbreviation of the zone at that date, so summer time reads `EDT`. The Delay
  comment and its email (`Conductor.Core.Stops.alert/1`) and the TechLead's to-do list (`Conductor.Core.ToDoReads`)
  use it. Stored times, fingerprints and the measures keep UTC.

  The zone is `owner_time_zone` in config/config.exs, an IANA name such as `America/New_York`; another owner sets
  their own and builds Conductor again. Core reads it at compile time, so this module stays pure. The `tz` database
  (`config :elixir, :time_zone_database`) gives Elixir each zone.
  """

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
end
