defmodule Conductor.Commands.PostChecks do
  @moduledoc """
  Posts the result of each Check that a walk ran on the newest commit of a Card's pull request, as one commit status
  `conductor/<Check>` for each Check (conductor#54; guides/architecture/card-lifecycle.md, section 3). So the Owner
  sees on the pull request which Check stops the Card. The CommandPicker picks it from a `ChecksRan` Event, and
  ObanUniqueJob runs it once for each commit and set of results.

  A wait of `CommentAnswered` says in words what it waits for (`Conductor.Core.Stops.words/1`, conductor#696): the
  Card has no Stop then, as its Engineer acts.

  It asks the Authorizer first; only the system Scope and the Owner may post the Checks of a Card. It stops at the first
  post that fails, and Oban runs the job again.
  """

  use Conductor.Command,
    name: :post_checks,
    params: [card: "card", head: "head", checks: "checks"]

  alias Conductor.Adapters.GitHost
  alias Conductor.Authorizer
  alias Conductor.Core.Stops
  alias Conductor.Scope

  @doc """
  Posts each of `checks`, a Check's name and its result (`pass`, `fail` or `wait`), on the commit `head` of `card`.
  """
  @spec run(Scope.t(), %{card: String.t(), head: String.t(), checks: [map()]}) ::
          :ok | {:error, term()}
  def run(%Scope{} = scope, %{card: card, head: head, checks: checks}) do
    with :ok <- Authorizer.authorize(scope, :post_checks, card),
         do: post(card, head, checks)
  end

  defp post(_card, _head, []), do: :ok

  defp post(card, head, [%{"check" => check, "result" => result} | rest]) do
    with :ok <- GitHost.post_status(card, head, check, result(check, result)),
         do: post(card, head, rest)
  end

  defp result(_check, "pass"), do: :pass
  defp result(_check, "fail"), do: :fail
  defp result("CommentAnswered", "wait"), do: {:wait, Stops.words(:comment)}
  defp result(_check, "wait"), do: :wait
end
