defmodule Conductor.Runtime.StateKeeper.CapacityRecorderTest do
  @moduledoc """
  A crossing of a budget sends the Owner one message, also over a restart of the StateKeeper (conductor#669): it reads
  the time of the newest message from its Action log.
  """

  # Not async: the StateKeeper is a named process.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.Activepieces.Flow
  alias Conductor.Adapters.MetricsStore.Store
  alias Conductor.BoardActions
  alias Conductor.Core.Facts.CapacityRead
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.Storage.Repo

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    {:ok, _card} = BoardActions.start_board()
    clock()
    :ok
  end

  # The time of the newest sample, so the Action log holds the time of the message.
  defp clock, do: :ok = StopsPass.run(DateTime.from_unix!(Store.now() + 60))

  defp send_read(samples) do
    fact = %CapacityRead{signals: [%{id: "server swap", kind: :swap, samples: samples}]}

    Flow.with_flow(fn ->
      :ok = StateKeeper.update(fact)
      Oban.drain_queue(queue: :default)
    end)
  end

  defp messages do
    receive do
      {:alert_flow_got, message} -> [message | messages()]
    after
      0 -> []
    end
  end

  defp restart do
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)
    clock()
  end

  # The samples of a signal past its budget, `minutes` later than the first read.
  defp later(minutes, samples \\ Store.line(80, 80)),
    do: for({at, value} <- samples, do: {at + minutes * 60, value})

  test "a restart sends no second message for the same crossing, and a new crossing after it sends one" do
    send_read(later(0))
    assert [%{"subject" => "Conductor: server swap is past its budget"}] = messages()

    restart()
    send_read(later(10))
    assert messages() == []

    # The swap fell back 30 minutes later, and crossed its budget again.
    restart()
    fell = List.replace_at(later(60), -5, {Store.now() + 40 * 60, 20.0})
    send_read(fell)
    assert [_one] = messages()
  end

  @tag :capture_log
  test "a failed read of the Action log sends no message, and the next read sends it" do
    Repo.query!("ALTER TABLE actions RENAME TO actions_away")
    send_read(later(0))
    assert messages() == []

    Repo.query!("ALTER TABLE actions_away RENAME TO actions")
    send_read(later(10))
    assert [_one] = messages()
  end
end
