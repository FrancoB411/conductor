defmodule Conductor.StuckWorker do
  @moduledoc """
  A job for the test of the hand-over of conductor#40: its first try runs until its Oban stops it, as a Command that a
  hand-over stops in its middle; a later try passes at once.
  """

  use Oban.Worker, queue: :stuck

  @impl true
  def perform(%Oban.Job{attempt: 1}) do
    receive do
      :never -> :ok
    end
  end

  def perform(%Oban.Job{}), do: :ok
end
