defmodule Conductor.Commands.MoveIntoBuild do
  @moduledoc """
  Moves a Card into Build on the Owner's grant (conductor#325). The Owner writes "move <repo>#<n> into Build" in the
  TechLead's chat, also from the phone, and the line makes one grant of the TechLead for that Card
  (`Conductor.Authorizer.GrantLine`). The TechLead then sends this Command through the API. The route spends the grant
  when ObanUniqueJob keeps the Command, and the Reason of the Command names the Owner's line.

  The move approves the Card as the Owner's own move on the Board does (guides/architecture/card-lifecycle.md, "The
  Owner's two approvals"): Conductor reads the approval from the column alone.

  A Card on no column of the Board stops the job with its reason, as a second try gives the same answer: the TechLead
  puts the Card in Draft first (`put_in_draft`). A job that spent a grant (`grant`, its id) adds to the reason that the
  Owner's grant stays live: the StateKeeper gives a stopped move its grant back as it logs the run, so the TechLead
  moves the Card again with no new line of the Owner (conductor#675; `Conductor.Runtime.StateKeeper.Grants`).

  It asks the Authorizer first; only the system Scope, the Owner and the TechLead with a live grant for the Card may
  move a Card into Build.
  """

  use Conductor.Command,
    name: :move_into_build,
    moves_card: true,
    params: [card: "card"],
    optional: [grant: "grant"],
    tool: [
      args: [card: "the Card, as <repo>#<n>"]
    ]

  alias Conductor.Adapters.GitHost
  alias Conductor.Authorizer
  alias Conductor.Scope

  @doc "Moves `card` into the Build column, when `scope` may do it."
  @spec run(Scope.t(), %{required(:card) => String.t(), optional(:grant) => integer()}) ::
          :ok | {:cancel, term()} | {:error, term()}
  def run(%Scope{} = scope, %{card: card} = params) do
    with :ok <- Authorizer.authorize(scope, :move_into_build, %{card: card, granted: []}) do
      case GitHost.move(card, "Build") do
        {:error, {:not_in_project, _project} = reason} -> {:cancel, refused(reason, params)}
        moved_or_error -> moved_or_error
      end
    end
  end

  # The reason of a refused move: it names the grant that stays live, when the job spent one.
  defp refused({:not_in_project, project}, %{grant: id}) when is_integer(id),
    do: {:not_in_project, project, "the Owner's grant stays live"}

  defp refused(reason, _params), do: reason
end
