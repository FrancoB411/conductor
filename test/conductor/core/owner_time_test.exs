defmodule Conductor.Core.OwnerTimeTest do
  # conductor#343: each time for a person shows in the Owner's time zone, America/New_York in config/config.exs.
  use ExUnit.Case, async: true

  alias Conductor.Core.OwnerTime

  doctest OwnerTime

  test "the hour before and after the change to summer time keeps its zone" do
    # Sun 2026-03-08: the clocks of New York go from 2:00 AM EST to 3:00 AM EDT.
    assert OwnerTime.format(~U[2026-03-08 06:59:00Z]) == "2026-03-08 1:59 AM EST"
    assert OwnerTime.format(~U[2026-03-08 07:00:00Z]) == "2026-03-08 3:00 AM EDT"
  end

  test "midnight and noon read as 12" do
    assert OwnerTime.format(~U[2026-12-08 05:00:00Z]) == "2026-12-08 12:00 AM EST"
    assert OwnerTime.format(~U[2026-12-08 17:05:00Z]) == "2026-12-08 12:05 PM EST"
  end
end
