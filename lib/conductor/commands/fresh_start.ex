defmodule Conductor.Commands.FreshStart do
  @moduledoc """
  Gives the Engineer of a Card a Fresh Start (conductor#33; guides/architecture/card-lifecycle.md, "The Fresh Start"). The
  CommandPicker picks it when CI fails on a second commit of the Card's pull request. The Engineer Adapter clears the
  Engineer's session and gives it its first prompt again, so the Engineer reads AGENTS.md and the Card with a fresh
  mind, and goes on from its own branch.

  The CommandPicker also picks it when Conductor's code review fails the newest commit (conductor#165): then it names
  the reviewed commit (`:review`), and the first prompt goes with the prompt of a failed review, which names the review
  comment, so the Engineer fixes from the Card, the guides and the review together.

  It asks the Authorizer first; only the system Scope and the Owner may give an Engineer a Fresh Start. With no Engineer
  running on the Card, it fails, and ObanUniqueJob tries it again: a Fresh Start that did not happen is never done.
  """

  use Conductor.Command, name: :fresh_start, optional: [review: "review"]

  alias Conductor.Adapters.Engineer
  alias Conductor.Authorizer
  alias Conductor.Commands.StartEngineer
  alias Conductor.Scope

  @doc """
  Clears the session of the Engineer of `card` and gives it its first prompt again, with the prompt of the failed
  review of `review` when the params name one, when `scope` may do it.
  """
  @spec run(Scope.t(), %{required(:card) => String.t(), optional(:review) => String.t()}) ::
          :ok | {:error, term()}
  def run(%Scope{} = scope, %{card: card} = params) do
    with :ok <- Authorizer.authorize(scope, :fresh_start, card) do
      if Engineer.running?(card),
        do: Engineer.fresh_start(card, params[:review], StartEngineer.epic(scope, card)),
        else: {:error, :not_running}
    end
  end
end
