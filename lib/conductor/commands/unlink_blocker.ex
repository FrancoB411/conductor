defmodule Conductor.Commands.UnlinkBlocker do
  @moduledoc """
  Ends the wait of a Card on another Card, its blocker (conductor#338): the TechLead sends this Command through the API
  for a dependency that no longer holds, and Conductor removes it with its own Git host token. At the next pass the
  GitHost Sensor reads the Card's blockers again, so its `blocked` Stop ends. The GitHost changes nothing for a pair
  that is not linked.

  It asks the Authorizer first; only the system Scope, the Owner and the TechLead may change a dependency.
  """

  use Conductor.Command,
    name: :unlink_blocker,
    params: [card: "card", blocker: "blocker"],
    tool: [
      args: [
        card: "the Card that waits, as <repo>#<n>",
        blocker: "the Card that it no longer waits on, as <repo>#<n>"
      ]
    ]

  alias Conductor.Adapters.GitHost
  alias Conductor.Authorizer
  alias Conductor.Scope

  @doc "Ends the wait of `card` on `blocker`, when `scope` may do it."
  @spec run(Scope.t(), %{card: String.t(), blocker: String.t()}) :: :ok | {:error, term()}
  def run(%Scope{} = scope, %{card: card, blocker: blocker}) do
    with :ok <- Authorizer.authorize(scope, :unlink_blocker, card),
         do: GitHost.unlink_blocker(card, blocker)
  end
end
