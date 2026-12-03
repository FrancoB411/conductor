defmodule Conductor.Stops do
  @moduledoc """
  The tests' read of the Stops of a Card (conductor#53). In this Card only the tests read the `stops` table, so the
  read lives here, not in lib/ (docs/decisions/0016-no-test-helpers-in-lib.md). dendral/conductor#94 moves `of_card/1`
  into lib/ behind the StateKeeper, the one owner of the table (guides/architecture/boundary.md, rule 11), calls it from
  the API, and points the tests of conductor#53 at it.
  """

  # Its own top-level boundary: only the tests call it. Runtime exports no Repo, so no boundary may read the table but
  # the StateKeeper's; this test read does, as each test file may, and the boundary compiler skips its calls out.
  # shortcut: a test read of the StateKeeper's table, dendral/conductor#94 moves it behind the StateKeeper.
  use Conductor.Boundaries.Declare, top_level?: true, check: [out: false], exports: []

  import Ecto.Query, only: [from: 2]

  alias Conductor.Runtime.Storage.Repo
  alias Conductor.Runtime.Storage.Stop

  @doc "The Stops of `card`, the oldest start first, with the open Stop last."
  @spec of_card(String.t()) :: [Stop.t()]
  def of_card(card),
    do: Repo.all(from(stop in Stop, where: stop.card == ^card, order_by: stop.began_at))
end
