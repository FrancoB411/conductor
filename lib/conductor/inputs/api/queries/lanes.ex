defmodule Conductor.Inputs.API.Queries.Lanes do
  @moduledoc """
  The Query of the lane of each active Engineer (conductor#182): each Card in Build or Review whose Engineer runs,
  with its title, its state (the words of the Cause of its open Stop, or "working"), whether that Stop became a Delay,
  and its time in that state at the time of the last Clock Fact. The Progress page shows one Lane card for each. The
  Owner and the TechLead read it; an Engineer may not. The StateKeeper reads it in its own process
  (`StateKeeper.lanes/0`), and reads no outside service.
  """

  use Conductor.Query

  alias Conductor.Authorizer
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Scope

  @doc """
  The lanes and the time of the last Clock Fact (`now`), when the Authorizer allows `scope` to read them;
  `{:error, reason}` when the StateKeeper cannot read them.
  """
  # Its own work budget (conductor#611): about 1.5 times the 2,646,843 reductions at master, with the data of 1,000
  # Card runs. The StateKeeper reads the Action log of each Card for its lane.
  @doc work_budget: 4_000_000
  @spec run(Scope.t()) :: {:ok, %{now: DateTime.t() | nil, lanes: [map()]}} | {:error, term()}
  def run(%Scope{} = scope) do
    with :ok <- Authorizer.authorize(scope, :read_lanes, :lanes),
         do: StateKeeper.lanes()
  end
end
