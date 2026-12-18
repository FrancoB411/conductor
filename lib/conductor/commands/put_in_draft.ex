defmodule Conductor.Commands.PutInDraft do
  @moduledoc """
  Puts a Card that is on no Board column into Draft (conductor#311). A Card that the TechLead files is on no board, so
  the Owner cannot see it: the TechLead sends this Command through the API, and Conductor adds the Card with its own
  Git host token, so the TechLead needs no board token of its own.

  It reuses the add of `Conductor.Commands.Board.Draft`: the GitHost adds the Card to Draft, adds nothing for a Card in
  Draft already, refuses a Card in another column, and never takes a Card of another project. A refused Card stops
  the job with its reason, as a second try gives the same answer: the Owner moves a Card on the Board.

  It asks the Authorizer first; only the system Scope, the Owner and the TechLead may put a Card in Draft.
  """

  use Conductor.Command,
    name: :put_in_draft,
    moves_card: true,
    tool: [
      args: [card: "the Card, as <repo>#<n>"]
    ]

  alias Conductor.Adapters.GitHost
  alias Conductor.Authorizer
  alias Conductor.Scope

  @doc "Adds `card` to the Draft column when it is on no column, when `scope` may do it."
  @spec run(Scope.t(), %{card: String.t()}) :: :ok | {:cancel, term()} | {:error, term()}
  def run(%Scope{} = scope, %{card: card}) do
    with :ok <- Authorizer.authorize(scope, :put_in_draft, card) do
      case GitHost.add(card, "Draft") do
        :ok -> :ok
        {:error, {:on_board, _column} = reason} -> {:cancel, reason}
        {:error, {:other_project, _project} = reason} -> {:cancel, reason}
        error -> error
      end
    end
  end
end
