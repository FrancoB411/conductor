defmodule Conductor.Commands.StopEngineer do
  @moduledoc """
  Ends the Engineer of a Card whose work ended: the Card got to Done, or the Owner took it off the Board (conductor#58).

  It asks the Authorizer first; only the system Scope and the Owner may end an Engineer. Then the Engineer Adapter ends
  the Engineer the way a person does, and removes the Card's clone when it holds no work that is not pushed. The
  Adapter works from what is on the machine, so a second run, such as a retry after a restart, changes nothing more.
  The Adapter's module in config knows the tool; this Command knows none.

  Then it removes the `Building` label of the Card through the GitHost, which StartEngineer added (conductor#83). A
  Card with no such label stays as it is, so a second run changes nothing more.
  """

  use Conductor.Command, name: :stop_engineer, run_off_board: true

  alias Conductor.Adapters.Engineer
  alias Conductor.Adapters.GitHost
  alias Conductor.Authorizer
  alias Conductor.Scope

  @doc "Ends the Engineer of `card` and removes its `Building` label, when `scope` may end it."
  @spec run(Scope.t(), %{card: String.t()}) :: :ok | {:error, term()}
  def run(%Scope{} = scope, %{card: card}) do
    with :ok <- Authorizer.authorize(scope, :stop_engineer, card),
         :ok <- Engineer.stop(card),
         do: GitHost.remove_label(card, "Building")
  end
end
