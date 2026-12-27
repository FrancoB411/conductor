defmodule Conductor.Inputs.MeasuresPass do
  @moduledoc """
  One pass of the Measures Sensor at a fixed time, for the tests of conductor#94: the Clock sends the time, as
  `Conductor.Inputs.StopsPass` does, then the Measures Sensor reads and sends the inputs of each due period. It lives in
  the boundary of the Sensors, as `StopsPass` does (docs/decisions/0016-no-test-helpers-in-lib.md).

  The old test GitHost has no text of a session (`GitHost.texts/2`, conductor#596), because an Engineer adds no new rule
  to it (docs/decisions/20261219211001-one-gitea-stand-in.md). So the pass answers that read with none. A test of the
  texts sets the Gitea Adapter, which reads them from the Gitea twin.
  """

  alias Conductor.Adapters.GitHost
  alias Conductor.Inputs.Sensors.Measures
  alias Conductor.Inputs.StopsPass

  @doc "Runs the pass at `now`, and waits for the StateKeeper to save the measures."
  @spec run(DateTime.t()) :: :ok
  def run(now) do
    if Application.fetch_env!(:conductor, :git_host) == GitHost.Fake,
      do: Mimic.stub(GitHost, :texts, fn _from, _to -> {:ok, []} end)

    :ok = StopsPass.run(now)
    :ok = Measures.read()
  end
end
