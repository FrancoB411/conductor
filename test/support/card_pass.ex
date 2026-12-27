defmodule Conductor.Inputs.CardPass do
  @moduledoc """
  One Poller pass for one Card, the one Card of the Build column, for the feature tests on the Gitea twin: each Sensor
  reads it from the GitHost that config names, the board reconcile gives the Board order, and ObanUniqueJob runs each
  Command picked.
  """

  alias Conductor.Adapters.GitHost
  alias Conductor.Core.Facts.BuildOrder
  alias Conductor.Core.Facts.Column
  alias Conductor.Inputs.Sensors
  alias Conductor.Runtime.StateKeeper

  @spec run(String.t()) :: :ok
  def run(card) do
    {:ok, column} = GitHost.column(card)
    :ok = StateKeeper.update(%Column{card: card, column: column})
    :ok = Sensors.GitHost.read(card)
    :ok = StateKeeper.update(%BuildOrder{order: [card]})
    Oban.drain_queue(queue: :default)
    :ok
  end
end
