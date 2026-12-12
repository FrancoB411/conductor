defmodule Conductor.Inputs.API.Queries.WorkstationShare do
  @moduledoc """
  The Query of the share of the workstation that each Engineer takes (conductor#456; guides/architecture/capacity.md,
  "The Engineers share the cores"): the BEAM schedulers of each Elixir run of an Engineer, and the most heavy runs of
  all Engineers at one time. The shims `mix` and `make` of each Engineer read it at each run
  (`priv/adapters/claude_code/heavy_run.sh`), so a Setting that the Owner saves holds at the next run, with no restart.
  """

  use Conductor.Query

  alias Conductor.Authorizer
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Scope

  @doc """
  The two Settings of the share, when the Authorizer allows `scope` to read them; `{:error, reason}` when the
  StateKeeper cannot read the Settings.
  """
  @spec run(Scope.t()) :: {:ok, map()} | {:error, term()}
  def run(%Scope{} = scope) do
    with :ok <- Authorizer.authorize(scope, :read_workstation_share),
         {:ok, %{settings: settings}} <- StateKeeper.controls() do
      {:ok,
       %{
         schedulers_per_engineer: settings["schedulers_per_engineer"],
         heavy_runs_at_once: settings["heavy_runs_at_once"]
       }}
    end
  end
end
