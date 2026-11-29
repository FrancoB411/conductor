defmodule Conductor.Inputs.Sensors.Board do
  @moduledoc """
  Reads the Owner's moves on the Board (guides/architecture/modules.md, section 1): the column of a Card, which it
  sends to the StateKeeper as a `Column` Fact. It reads through the GitHost Adapter and changes nothing.
  """

  alias Conductor.Adapters.GitHost
  alias Conductor.Core.Facts.Column
  alias Conductor.Runtime.StateKeeper

  @doc "Reads the column of `card` and sends it to the StateKeeper."
  # shortcut: the test calls read/1, the Timers cards run each Sensor at an interval
  @spec read(String.t()) :: :ok
  def read(card) do
    {:ok, column} = GitHost.column(card)
    StateKeeper.update(%Column{card: card, column: column})
  end
end
