defmodule Conductor.Inputs.EngineerRuns do
  @moduledoc """
  Runs an Engineer on each Card of a test, as the tests of the Progress page need it (conductor#485, conductor#497):
  one Poller pass, then for each Card the Owner's drag into Build and the Engineer's first prompt, then one Poller pass
  5 minutes later. It lives in the boundary of the Sensors, as `Conductor.Inputs.StopsPass` and
  `Conductor.Inputs.HookPass` do; the test gives the drag (`Conductor.BoardActions.drag_into_build/1`), which moves the
  Card on the test GitHost, outside this boundary.
  """

  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.StopsPass

  @doc "Runs an Engineer on each of `cards` at `t0`: `drag` moves a Card into Build and runs the board reconcile."
  @spec run([String.t()], DateTime.t(), (String.t() -> :ok)) :: :ok
  def run(cards, t0, drag) do
    pass(DateTime.add(t0, -60))

    for card <- cards do
      :ok = drag.(card)
      HookPass.send(card, "UserPromptSubmit", t0, %{"prompt" => "Go on."})
    end

    pass(DateTime.add(t0, 5 * 60))
  end

  @doc "One Poller pass at `now`, then each Command it picked."
  @spec pass(DateTime.t()) :: :ok
  def pass(now) do
    StopsPass.run(now)
    Oban.drain_queue(queue: :default)
    :ok
  end
end
