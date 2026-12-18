defmodule Conductor.Inputs.API.CheckAgainRoute do
  @moduledoc """
  The route of the Command `run_check_again` (`{"card": ..., "check": ...}`, conductor#204), which runs one Check of a
  Card again; `Conductor.Inputs.API.CommandRoute` hands it the request. It changes no OutsideWorld, so it does not wait
  in ObanUniqueJob: the StateKeeper records it at once, as a Fact of the Card, with the time of the Clock, and the
  reply names the Check (202). A request that runs nothing gets 409, which names the Check (`not_run`) and the reason,
  such as the Check where the walk stops first (conductor#473). The StateKeeper finds the Check by its name in the list
  of the Checks, so no text of a request becomes an atom: a name of no Check gets 422 with the list of names, and a
  Card that the StateKeeper holds no Facts of gets 404.

  A request for `Shipped` first reads the Card again through the Board Sensor (conductor#514): the Board Sensor reads
  no Card in Done, so a smoke status that reported on the merge commit after the merge reaches the Check only by this
  read. It also gives the Facts of a merged Card that a restart dropped.
  """

  alias Conductor.Authorizer
  alias Conductor.Inputs.API.Reply
  alias Conductor.Inputs.Sensors.Board
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Scope

  @doc "The answer of `run_check_again` with `params` for `scope`: its status and body."
  @spec run(Scope.t(), map()) :: Reply.answer()
  def run(scope, %{"card" => card, "check" => name}) when is_binary(card) and is_binary(name) do
    with :ok <- Authorizer.authorize(scope, :run_check_again, card),
         :ok <- read_again(card, name),
         :ok <- StateKeeper.run_again(card, name, StateKeeper.now()) do
      {202, %{ran_again: name, card: card}}
    else
      error -> refuse(scope, card, name, error)
    end
  end

  def run(_scope, _params),
    do:
      Reply.refusal(
        422,
        "the Command run_check_again needs the parameters card, as <repo>#<n>, and check, the name of a Check"
      )

  defp refuse(scope, card, _name, {:error, :unauthorized}),
    do: Reply.refusal(403, "the Role #{scope.role} may not run_check_again on #{card}")

  defp refuse(_scope, _card, name, {:error, {:unknown_check, names}}),
    do: Reply.refusal(422, "no Check named #{name}; the Checks are " <> Enum.join(names, ", "))

  defp refuse(_scope, card, _name, {:error, :unknown_card}),
    do: Reply.refusal(404, "Conductor holds no Facts of #{card}")

  # A request that runs nothing: the answer names why, not ran_again (conductor#473).
  defp refuse(_scope, card, name, {:error, {:not_run, reason}}) do
    {409, %{error: error, reason: reason}} = Reply.refusal(409, reason)
    {409, %{error: error, reason: reason, not_run: name, card: card}}
  end

  # A request to run Shipped again reads the Card first, with the statuses of its merge commit (conductor#514). A Card
  # that the Board does not hold keeps the Facts the StateKeeper has.
  defp read_again(card, "Shipped") do
    case Board.read(card) do
      :ok -> :ok
      {:error, _not_read} -> :ok
    end
  end

  defp read_again(_card, _name), do: :ok
end
