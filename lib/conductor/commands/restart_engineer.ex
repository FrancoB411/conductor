defmodule Conductor.Commands.RestartEngineer do
  @moduledoc """
  Restarts the Engineer of one Card, and may swap its model or its AI Coding Tool (conductor#212;
  docs/decisions/20261205211830-restart-one-engineer.md). The Owner or the TechLead sends it through the API
  when one Engineer is stuck, runs on the wrong model, or lost a connection; the other Engineers keep running.

  The AI Session Adapter ends the session of the Card's Engineer, keeps its clone, so no work is lost
  (docs/decisions/20261204162842-engineer-ends-with-its-work.md), and starts it again in the clone with its first
  prompt. `model` and `tool` name the new model and the new tool; with none, the Engineer keeps its own. A name that
  the config does not list restarts nothing, and the error names the listed values.

  It reads the Card, so the first prompt lists each line of its `### Enforced Rules` as a task (conductor#260), and
  holds the Feature of the Card's Epic (`StartEngineer.epic/3`, conductor#201).

  It asks the Authorizer first; only the system Scope, the Owner and the TechLead may restart an Engineer.
  """

  use Conductor.Command,
    name: :restart_engineer,
    moves_card: true,
    optional: [model: "model", tool: "tool"],
    tool: [
      args: [card: "the Card, as <repo>#<n>"],
      optional: [
        model: "the new model; leave it out to keep the Engineer's model",
        tool: "the new AI Coding Tool; leave it out to keep the Engineer's tool"
      ]
    ]

  alias Conductor.Adapters.AISession
  alias Conductor.Adapters.GitHost
  alias Conductor.Authorizer
  alias Conductor.Commands.StartEngineer
  alias Conductor.Core.CardSpec
  alias Conductor.Scope

  @doc """
  Restarts the Engineer of `card` in its clone, on the model and the tool that the params name, when `scope` may do it.
  """
  @spec run(Scope.t(), %{
          required(:card) => String.t(),
          optional(:model) => String.t() | nil,
          optional(:tool) => String.t() | nil
        }) :: :ok | {:error, term()}
  def run(%Scope{} = scope, %{card: card} = params) do
    with :ok <- Authorizer.authorize(scope, :restart_engineer, card),
         {:ok, %{body: body} = text} <- GitHost.card(card),
         do:
           AISession.restart(
             card,
             params[:model],
             params[:tool],
             CardSpec.enforced_rules(body),
             StartEngineer.epic(scope, card, text.milestone)
           )
  end
end
