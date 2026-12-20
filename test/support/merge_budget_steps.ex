defmodule Conductor.MergeBudgetSteps do
  @moduledoc """
  Steps on the merge budget of the StateKeeper, for the feature tests of conductor#537 and conductor#615. It reads the
  `merge-not-run` Stops of a Card. It restarts the StateKeeper as a deploy restarts Conductor.

  The tests make the Cards and the merges on the Gitea twin (`Conductor.Adapters.GitHost.Gitea.Twin.green_in_review/2`
  and `merged_after_green/2`). The tests run the Sensors themselves, because the passes live in the boundary of the
  Sensors (`Conductor.Inputs.StopsPass`).
  """

  # Its own top-level boundary: only the feature tests call it.
  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [{Conductor, :compile}, Conductor.Runtime],
    exports: []

  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.StateKeeper.Stops

  @doc "The `merge-not-run` Stops of `card`."
  @spec merge_not_run(String.t()) :: [struct()]
  def merge_not_run(card) do
    {:ok, stops} = Stops.of_card(card)
    for %{cause: "merge-not-run"} = stop <- stops, do: stop
  end

  @doc "A deploy restarts Conductor: the StateKeeper starts again from the saved Facts and the `stops` table."
  @spec restart() :: :ok
  def restart do
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)
    :ok
  end
end
