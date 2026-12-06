defmodule Conductor.Commands.StartTechLead do
  @moduledoc """
  Starts the TechLead when no session of it runs (conductor#291). The CommandPicker picks it when the Engineers Sensor
  first finds no TechLead session, so Conductor starts a TechLead wherever it runs, with no harness.

  It asks the AI Session Adapter whether the TechLead's session runs. When none runs, the Adapter starts it on the
  tool of the config, with its first prompt: its newest hand-off, or the introduction on a new install. The session is
  the guard, as for an Engineer (docs/decisions/0005-engineer-start.md), so a restart of Conductor never starts a
  second TechLead. It asks the Authorizer first; only the system Scope and the Owner may start the TechLead.
  """

  use Conductor.Command, name: :start_tech_lead

  alias Conductor.Adapters.AISession
  alias Conductor.Authorizer
  alias Conductor.Scope

  @doc "Starts the TechLead when no session of it runs, when `scope` may start it."
  @spec run(Scope.t(), %{card: String.t()}) :: :ok | {:error, term()}
  def run(%Scope{} = scope, %{card: _tech_lead}) do
    with :ok <- Authorizer.authorize(scope, :start_tech_lead),
         do: if(AISession.tech_lead_running?(), do: :ok, else: AISession.start_tech_lead())
  end
end
