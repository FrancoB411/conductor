defmodule Conductor.Inputs.BuildQueueReads do
  @moduledoc """
  The tests' read of a Card in Build on the Gitea twin, for the feature tests of a branch update (conductor#495,
  conductor#588). It lives in the boundary of the Sensors, as `Conductor.Inputs.EngineerRuns` does.
  """

  alias Conductor.Core.Facts.BuildOrder
  alias Conductor.Inputs.Sensors
  alias Conductor.Runtime.StateKeeper

  @doc """
  The GitHost Sensor reads the Card's pull request, then the Build order names the Card. The Build queue pass of that
  order picks the update of a branch behind master (conductor#548), so the order comes after the read.
  """
  @spec read(String.t()) :: :ok
  def read(card) do
    :ok = Sensors.GitHost.read(card)
    :ok = StateKeeper.update(%BuildOrder{order: [card]})
  end
end
