defmodule Conductor.Commands.RemoveBuildingLabel do
  @moduledoc """
  Removes the `Building` label of a Card whose Engineer stopped while its work goes on: the Engineer exited, crashed
  or lost its session (conductor#202). StartEngineer adds the label again when it starts the Card's next Engineer.

  It asks the Authorizer first; only the system Scope and the Owner may remove the label. Then it asks the Engineer
  Adapter whether an Engineer runs on the Card, and removes nothing when one runs: a removal that waited until after
  the next start leaves the label of that Engineer. A Card with no such label stays as it is, so a second run changes
  nothing more.
  """

  use Conductor.Command

  alias Conductor.Adapters.Engineer
  alias Conductor.Adapters.GitHost
  alias Conductor.Authorizer
  alias Conductor.Scope

  @doc "Removes the `Building` label of `card` when no Engineer runs on it, and when `scope` may remove it."
  @spec run(Scope.t(), %{card: String.t()}) :: :ok | {:error, term()}
  def run(%Scope{} = scope, %{card: card}) do
    with :ok <- Authorizer.authorize(scope, :remove_building_label, card),
         do: if(Engineer.running?(card), do: :ok, else: GitHost.remove_label(card, "Building"))
  end
end
