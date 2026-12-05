defmodule Conductor.Commands.MoveCard do
  @moduledoc """
  Moves a Card into the Board column of its Stage through the GitHost Adapter (guides/architecture/card-lifecycle.md,
  "Board sync"). The CommandPicker picks it when the Card's Stage is later than its column, so the move goes forward
  only. It asks the Authorizer first; only the system Scope and the Owner may move a Card.
  """

  use Conductor.Command, name: :move_card, params: [card: "card", column: "column"]

  alias Conductor.Adapters.GitHost
  alias Conductor.Authorizer
  alias Conductor.Scope

  @doc "Moves `card` into `column`, when `scope` may move it."
  @spec run(Scope.t(), %{card: String.t(), column: String.t()}) :: :ok | {:error, term()}
  def run(%Scope{} = scope, %{card: card, column: column}) do
    with :ok <- Authorizer.authorize(scope, :move_card, card), do: GitHost.move(card, column)
  end
end
