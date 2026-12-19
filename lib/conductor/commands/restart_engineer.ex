defmodule Conductor.Commands.RestartEngineer do
  @moduledoc """
  Restarts the Engineer of one Card, and may swap its model or its AI Coding Tool (conductor#212;
  docs/decisions/20261205211830-restart-one-engineer.md). The Owner or the TechLead sends it through the API
  when one Engineer is stuck, runs on the wrong model, or lost a connection; the other Engineers keep running.

  The AI Session Adapter ends the session of the Card's Engineer, keeps its clone, so no work is lost
  (docs/decisions/20261204162842-engineer-ends-with-its-work.md), and starts it again in the clone with its first
  prompt. `model` and `tool` name the new model and the new tool; with none, the Engineer keeps its own. A name that
  the config does not list restarts nothing, and the error names the listed values.

  The first prompt lists each line of the Card's `### Enforced Rules` as a task (conductor#260), and holds the Feature
  of the Card's Epic (conductor#201). The job holds the Card text and the Epic with its Feature, from the Facts: the
  API and the CommandPicker put them in (conductor#526), so the Command reads no Card and no milestone from the
  GitHost (guides/architecture/boundary.md, rule 4).

  It asks the Authorizer first; only the system Scope, the Owner and the TechLead may restart an Engineer.
  """

  use Conductor.Command,
    name: :restart_engineer,
    moves_card: true,
    params: [card: "card", card_text: "card_text", epic: "epic", feature: "feature"],
    optional: [model: "model", tool: "tool"],
    tool: [
      args: [card: "the Card, as <repo>#<n>"],
      optional: [
        model: "the new model; leave it out to keep the Engineer's model",
        tool: "the new AI Coding Tool; leave it out to keep the Engineer's tool"
      ]
    ]

  alias Conductor.Adapters.AISession
  alias Conductor.Authorizer
  alias Conductor.Core.CardSpec
  alias Conductor.Core.Epic
  alias Conductor.Scope

  @doc """
  Restarts the Engineer of `card` in its clone, on the model and the tool that the params name, when `scope` may do it.
  The first prompt lists the Enforced Rules of `card_text` and holds the Feature of `epic`.
  """
  @spec run(Scope.t(), %{
          required(:card) => String.t(),
          optional(:card_text) => String.t() | nil,
          optional(:epic) => String.t() | nil,
          optional(:feature) => String.t() | nil,
          optional(:model) => String.t() | nil,
          optional(:tool) => String.t() | nil
        }) :: :ok | {:error, term()}
  def run(%Scope{} = scope, %{card: card} = params) do
    with :ok <- Authorizer.authorize(scope, :restart_engineer, card),
         do:
           AISession.restart(
             card,
             params[:model],
             params[:tool],
             CardSpec.enforced_rules(params[:card_text] || ""),
             Epic.with_feature(params[:epic], params[:feature])
           )
  end
end
