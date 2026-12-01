defmodule Conductor.Commands.StepBack do
  @moduledoc """
  Makes the Engineer of a Card step back (conductor#33; guides/architecture/card-lifecycle.md, "The step back"). The
  CommandPicker picks it when CI fails on a second commit of the Card's pull request. The Engineer Adapter clears the
  Engineer's session and gives it its first prompt again, so the Engineer reads AGENTS.md and the Card with a fresh
  mind, and goes on from its own branch.

  It asks the Authorizer first; only the system Scope and the Owner may make an Engineer step back. With no Engineer
  running on the Card, it fails, and ObanUniqueJob tries it again: a step back that did not happen is never done.
  """

  use Conductor.Command

  alias Conductor.Adapters.Engineer
  alias Conductor.Authorizer
  alias Conductor.Scope

  @doc "Clears the session of the Engineer of `card` and gives it its first prompt again, when `scope` may do it."
  @spec run(Scope.t(), %{card: String.t()}) :: :ok | {:error, term()}
  def run(%Scope{} = scope, %{card: card}) do
    with :ok <- Authorizer.authorize(scope, :step_back, card) do
      if Engineer.running?(card), do: Engineer.step_back(card), else: {:error, :not_running}
    end
  end
end
