defmodule Conductor.Commands.StopEngineer do
  @moduledoc """
  Ends the Engineer of a Card whose work ended (`Conductor.Core.Work.over/2`): the Card got to Done, the Owner took it
  off the Board, or its issue is closed (conductor#58, conductor#464). It ends no Engineer of a Card that the
  StateKeeper does not hold: the Board Sensor reads that Card from Gitea first (conductor#541).

  It asks the Authorizer first; only the system Scope and the Owner may end an Engineer. Then the AI Session Adapter ends
  the Engineer the way a person does, when it runs, and deletes the Card's Linux user with its clone (conductor#478). The
  Adapter works from what is on the machine, so a second run, such as a retry after a restart, changes nothing more.
  The Adapter's module in config knows the tool; this Command knows none.

  Then it removes the `Building` label of the Card through the GitHost, which StartEngineer added (conductor#83). A
  Card with no such label stays as it is, so a second run changes nothing more.

  With `label_only: true`, the Engineer stopped by itself while the Card's work goes on: it exited, crashed or lost its
  session (conductor#202). Then the Command ends no Engineer and only removes the label. It removes nothing when an
  Engineer runs on the Card again: a removal that waited until after the next start leaves the label of that Engineer.
  """

  use Conductor.Command,
    name: :stop_engineer,
    moves_card: true,
    optional: [label_only: "label_only"],
    run_off_board: true

  alias Conductor.Adapters.AISession
  alias Conductor.Adapters.GitHost
  alias Conductor.Authorizer
  alias Conductor.Scope

  @doc """
  Ends the Engineer of `card` and removes its `Building` label, when `scope` may end it. With `label_only: true`, it
  only removes the label, and only when no Engineer runs on `card`.
  """
  @spec run(Scope.t(), %{required(:card) => String.t(), optional(:label_only) => true}) ::
          :ok | {:error, term()}
  def run(%Scope{} = scope, %{card: card, label_only: true}) do
    with :ok <- Authorizer.authorize(scope, :stop_engineer, card),
         do: if(AISession.running?(card), do: :ok, else: GitHost.remove_label(card, "Building"))
  end

  def run(%Scope{} = scope, %{card: card}) do
    with :ok <- Authorizer.authorize(scope, :stop_engineer, card),
         :ok <- AISession.stop(card),
         do: GitHost.remove_label(card, "Building")
  end
end
