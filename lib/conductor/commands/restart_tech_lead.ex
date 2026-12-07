defmodule Conductor.Commands.RestartTechLead do
  @moduledoc """
  Restarts the TechLead from its hand-off, and may swap its model or its AI Coding Tool (conductor#291). The TechLead
  writes its hand-off into its hand-off folder and sends this Command through the API with the path; the Owner may
  send it too. It replaces the restart through the harness.

  The AI Session Adapter ends the TechLead's session and starts it again, as RestartEngineer does for a Card's Engineer
  (conductor#212), with the first prompt that names `handoff`; with none, the newest hand-off of the folder. `model`
  and `tool` name the new model and the new tool; with none, the TechLead keeps its own. A name that the config does
  not list restarts nothing, and the error names the listed values.

  It asks the Authorizer first; only the system Scope, the Owner and the TechLead may restart the TechLead.
  """

  use Conductor.Command,
    name: :restart_tech_lead,
    optional: [handoff: "handoff", model: "model", tool: "tool"],
    tool: [
      args: [],
      optional: [
        handoff:
          "the path of your hand-off; leave it out to name the newest file of the hand-off folder",
        model: "the new model; leave it out to keep yours",
        tool: "the new AI Coding Tool; leave it out to keep yours"
      ]
    ]

  alias Conductor.Adapters.AISession
  alias Conductor.Authorizer
  alias Conductor.Scope

  @doc "Restarts the TechLead with the hand-off, the model and the tool that the params name, when `scope` may do it."
  @spec run(Scope.t(), %{
          required(:card) => String.t(),
          optional(:handoff) => String.t() | nil,
          optional(:model) => String.t() | nil,
          optional(:tool) => String.t() | nil
        }) :: :ok | {:error, term()}
  def run(%Scope{} = scope, %{card: _tech_lead} = params) do
    with :ok <- Authorizer.authorize(scope, :restart_tech_lead),
         do: AISession.restart_tech_lead(params[:handoff], params[:model], params[:tool])
  end
end
