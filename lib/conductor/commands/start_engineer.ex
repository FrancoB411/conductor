defmodule Conductor.Commands.StartEngineer do
  @moduledoc """
  Starts the Engineer of a Card: the fix Command of the Check `PullRequestOpen` (docs/decisions/0005-engineer-start.md).

  It asks the Engineer Adapter whether an Engineer runs on the Card. When none runs, the Adapter starts one in the
  Card's own clone. Then the Card gets the `Building` label. So a restart of Conductor never starts a second Engineer.
  The Adapter's module in config knows the tool; this Command knows none. It asks the Authorizer first; only the
  system Scope and the Owner may start an Engineer.

  Before a start it reads the Card, so the first prompt lists each line of its `### Rules It Keeps` as a task
  (conductor#260).
  """

  use Conductor.Command, name: :start_engineer

  alias Conductor.Adapters.Engineer
  alias Conductor.Adapters.GitHost
  alias Conductor.Authorizer
  alias Conductor.Core.CardSpec
  alias Conductor.Scope

  @label "Building"

  @doc "Starts the Engineer of `card` once, when `scope` may start it, and adds the `Building` label."
  @spec run(Scope.t(), %{card: String.t()}) :: :ok | {:error, term()}
  def run(%Scope{} = scope, %{card: card}) do
    # The label comes after the start, each time, so a failed label add retries with no second Engineer.
    with :ok <- Authorizer.authorize(scope, :start_engineer, card),
         :ok <- if(Engineer.running?(card), do: :ok, else: start(card)),
         do: GitHost.add_label(card, @label)
  end

  defp start(card) do
    with {:ok, %{body: body}} <- GitHost.card(card),
         do: Engineer.start(card, CardSpec.keeps(body))
  end
end
