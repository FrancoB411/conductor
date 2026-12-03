defmodule Conductor.Runtime.StateKeeper.Stops do
  @moduledoc """
  The read of the Stops of a Card, for the tests of conductor#53. It belongs to the StateKeeper, the one owner of the
  `stops` table (guides/architecture/boundary.md, rule 11): its name puts it in the StateKeeper's boundary, Runtime, as
  the StateKeeper's helper `StateKeeper.StopRecorder` is. In this Card only the tests read the Stops, so it lives here,
  not in lib/ (docs/decisions/0016-no-test-helpers-in-lib.md). dendral/conductor#94 moves this file into lib/ with no
  change, adds it to the StateKeeper's files in test/architecture/only_state_keeper_stores_test.exs, and calls it from
  the API.
  """

  import Ecto.Query, only: [from: 2]

  alias Conductor.Runtime.Storage.Repo
  alias Conductor.Runtime.Storage.Stop

  @doc "The Stops of `card`, the oldest start first, with the open Stop last."
  @spec of_card(String.t()) :: [Stop.t()]
  def of_card(card),
    do: Repo.all(from(stop in Stop, where: stop.card == ^card, order_by: stop.began_at))
end
