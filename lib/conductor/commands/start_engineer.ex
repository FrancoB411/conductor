defmodule Conductor.Commands.StartEngineer do
  @moduledoc """
  Starts the Engineer of a Card: the fix Command of the Check `PullRequestOpen` (docs/decisions/0005-engineer-start.md).

  It asks the AI Session Adapter whether an Engineer runs on the Card. When none runs, the Adapter starts one in the
  Card's own clone. Then the Card gets the `Building` label. So a restart of Conductor never starts a second Engineer.
  The Adapter's module in config knows the tool; this Command knows none. It asks the Authorizer first; only the
  system Scope and the Owner may start an Engineer.

  The first prompt lists each line of the Card's `### Enforced Rules` as a task (conductor#260), and, for a Card of an
  Epic, holds the Epic's Feature (conductor#201, conductor#425; guides/architecture/card-lifecycle.md, "Epic done"). The
  job holds the Card text and the Epic with its Feature, from the Facts that the GitHost Sensor read
  (`CommandPicker.with_card_text/2`, conductor#526), so the Command reads no Card and no milestone from the GitHost
  (guides/architecture/boundary.md, rule 4). A job of an older form holds neither, and gives the first prompt alone.
  """

  use Conductor.Command,
    name: :start_engineer,
    moves_card: true,
    params: [card: "card", card_text: "card_text", epic: "epic", feature: "feature"],
    tool: [
      args: [card: "the Card, as <repo>#<n>"]
    ]

  alias Conductor.Adapters.AISession
  alias Conductor.Adapters.GitHost
  alias Conductor.Authorizer
  alias Conductor.Core.CardSpec
  alias Conductor.Core.Epic
  alias Conductor.Scope

  @label "Building"

  @doc """
  Starts the Engineer of `card` once, when `scope` may start it, and adds the `Building` label. The first prompt
  lists the Enforced Rules of `card_text` and holds the Feature of `epic`.
  """
  @spec run(Scope.t(), %{
          required(:card) => String.t(),
          optional(:card_text) => String.t() | nil,
          optional(:epic) => String.t() | nil,
          optional(:feature) => String.t() | nil
        }) :: :ok | {:error, term()}
  def run(%Scope{} = scope, %{card: card} = params) do
    # The label comes after the start, each time, so a failed label add retries with no second Engineer.
    with :ok <- Authorizer.authorize(scope, :start_engineer, card),
         :ok <- if(AISession.running?(card), do: :ok, else: start(card, params)),
         do: GitHost.add_label(card, @label)
  end

  defp start(card, params),
    do:
      AISession.start(
        card,
        CardSpec.enforced_rules(params[:card_text] || ""),
        Epic.with_feature(params[:epic], params[:feature])
      )
end
