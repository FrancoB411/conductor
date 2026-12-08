defmodule Conductor.Commands.LinkBlocker do
  @moduledoc """
  Makes a Card wait on another Card, its blocker (conductor#338): the TechLead sends this Command through the API, and
  Conductor writes the dependency with its own Git host token, so the TechLead needs no Git host token of its own. The
  GitHost changes nothing for a pair that is linked already.

  It asks the Authorizer first; only the system Scope, the Owner and the TechLead may change a dependency.
  """

  use Conductor.Command,
    name: :link_blocker,
    params: [card: "card", blocker: "blocker"],
    tool: [
      args: [
        card: "the Card that waits, as <repo>#<n>",
        blocker: "the Card that it waits on, as <repo>#<n>"
      ]
    ]

  alias Conductor.Adapters.GitHost
  alias Conductor.Authorizer
  alias Conductor.Scope

  @doc "Makes `card` wait on `blocker`, when `scope` may do it."
  @spec run(Scope.t(), %{card: String.t(), blocker: String.t()}) :: :ok | {:error, term()}
  def run(%Scope{} = scope, %{card: card, blocker: blocker}) do
    with :ok <- Authorizer.authorize(scope, :link_blocker, card),
         do: GitHost.link_blocker(card, blocker)
  end
end
