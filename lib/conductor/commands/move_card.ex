defmodule Conductor.Commands.MoveCard do
  @moduledoc """
  Moves a Card into the Board column of its Stage through the GitHost Adapter (guides/architecture/card-lifecycle.md,
  "Board sync"). The CommandPicker picks it when the Card's Stage is later than its column, so the move goes forward
  only. It asks the Authorizer first; only the system Scope and the Owner may move a Card.

  A Card in no column of the Board goes to Draft with one comment, and the Command stops
  (`Conductor.Commands.Board.Draft`, conductor#49): the Owner's move into Build approves it again.
  """

  use Conductor.Command,
    name: :move_card,
    moves_card: true,
    params: [card: "card", column: "column"]

  alias Conductor.Adapters.GitHost
  alias Conductor.Authorizer
  alias Conductor.Commands.Board.Draft
  alias Conductor.Scope

  @doc "Moves `card` into `column`, when `scope` may move it."
  @spec run(Scope.t(), %{card: String.t(), column: String.t()}) ::
          :ok | {:cancel, :not_on_board} | {:error, term()}
  def run(%Scope{} = scope, %{card: card, column: column}) do
    with :ok <- Authorizer.authorize(scope, :move_card, card) do
      case GitHost.move(card, column) do
        {:error, {:not_in_project, _project}} = refusal -> Draft.put(card, :move_card, refusal)
        moved_or_error -> moved_or_error
      end
    end
  end
end
