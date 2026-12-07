defmodule Conductor.Runtime.StateKeeper.Stops do
  @moduledoc """
  The read of the Stops of a Card, for the tests of conductor#53. It calls `StateKeeper.stops_of/1`: the StateKeeper,
  the one owner of the `stops` table (guides/architecture/boundary.md, rule 11), reads the table in its own process, so
  the caller never calls `Repo`. The StateKeeper writes the Stops of a Clock Fact before it takes the next call, so the
  read sees them. A failed read gives `{:error, reason}`, so a caller never crashes on it. The tests of conductor#53 read
  the Stops of a Card through it, and the Punch list of the API reads every Stop through the StateKeeper
  (conductor#94).
  """

  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.Storage.Stop

  @doc "The Stops of `card`, the oldest start first, with the open Stop last; `{:error, reason}` when the read fails."
  @spec of_card(String.t()) :: {:ok, [Stop.t()]} | {:error, term()}
  def of_card(card), do: StateKeeper.stops_of(card)
end
