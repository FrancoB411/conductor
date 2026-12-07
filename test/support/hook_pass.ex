defmodule Conductor.Inputs.HookPass do
  @moduledoc """
  One hook of an AI session at a fixed time, for the tests of conductor#121: one Poller pass at that time, as
  `Conductor.Inputs.StopsPass` runs it (the Engineers Sensor reads the running sessions, then the Clock sends the time),
  then the hook, as the hook script of the session sends it to the API. The EngineerState Sensor records it at the time
  of that last Clock Fact. It lives in the boundary of the Sensors, as `StopsPass` does, so the Sensors export nothing
  for the tests (docs/decisions/0016-no-test-helpers-in-lib.md).
  """

  alias Conductor.Inputs.Sensors.EngineerState
  alias Conductor.Inputs.StopsPass

  @doc """
  Sends the hook `hook` of the session of `session`, a Card or `:tech_lead`, with `input` in the hook input of Claude
  Code, at the time `at`.
  """
  @spec send(String.t() | :tech_lead, String.t(), DateTime.t(), map()) :: :ok
  def send(session, hook, at, input) do
    :ok = StopsPass.run(DateTime.truncate(at, :second))
    {:ok, _fact} = EngineerState.record(session, Map.put(input, "hook_event_name", hook))
    :ok
  end
end
