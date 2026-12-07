defmodule Conductor.Commands.StartEngineer do
  @moduledoc """
  Starts the Engineer of a Card: the fix Command of the Check `PullRequestOpen` (docs/decisions/0005-engineer-start.md).

  It asks the AI Session Adapter whether an Engineer runs on the Card. When none runs, the Adapter starts one in the
  Card's own clone. Then the Card gets the `Building` label. So a restart of Conductor never starts a second Engineer.
  The Adapter's module in config knows the tool; this Command knows none. It asks the Authorizer first; only the
  system Scope and the Owner may start an Engineer.

  Before a start it reads the Card, so the first prompt lists each line of its `### Rules It Keeps` as a task
  (conductor#260), and, for a Card of an Epic, holds the Epic's Feature (conductor#201; guides/architecture/
  card-lifecycle.md, "Epic done"). `epic/2` reads the Feature; FreshStart and RestartEngineer read it the same way,
  since each gives the first prompt again.
  """

  use Conductor.Command,
    name: :start_engineer,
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

  @doc "Starts the Engineer of `card` once, when `scope` may start it, and adds the `Building` label."
  @spec run(Scope.t(), %{card: String.t()}) :: :ok | {:error, term()}
  def run(%Scope{} = scope, %{card: card}) do
    # The label comes after the start, each time, so a failed label add retries with no second Engineer.
    with :ok <- Authorizer.authorize(scope, :start_engineer, card),
         :ok <- if(AISession.running?(card), do: :ok, else: start(scope, card)),
         do: GitHost.add_label(card, @label)
  end

  defp start(scope, card) do
    with {:ok, %{body: body}} <- GitHost.card(card),
         do: AISession.start(card, CardSpec.keeps(body), epic(scope, body))
  end

  @doc """
  The Epic that `body`, the text of a Card, names, with the text of its Feature, for the first prompt of the Card's
  Engineer; nil for a Card of no Epic, and for an Epic that the GitHost cannot read or whose Feature it cannot find:
  `SpecValid` keeps such a Card in Draft. It takes the caller's Scope first, as each public function of a Command does;
  the caller has asked the Authorizer already.
  """
  @spec epic(Scope.t(), String.t()) :: AISession.epic()
  def epic(%Scope{}, body) do
    with epic when is_binary(epic) <- Epic.of(body),
         {:ok, %{body: epic_body}} <- GitHost.card(epic),
         {:ok, feature} <- Epic.feature_text(epic_body) do
      %{epic: epic, feature: feature}
    else
      _none -> nil
    end
  end
end
