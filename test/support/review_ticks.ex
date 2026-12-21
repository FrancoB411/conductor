defmodule Conductor.Inputs.ReviewTicks do
  @moduledoc """
  The Poller passes of the code review feature tests of conductor#590 and conductor#651. Each pass reads one Card
  with each Sensor, gives the Board order of the Build column, and runs each Command picked. It reads the GitHost that
  config names, the Gitea twin in those tests. It lives in the boundary of the Sensors, as
  `Conductor.Inputs.BuildQueueReads` does.
  """

  alias Conductor.Adapters.GitHost
  alias Conductor.Core.Facts.BuildOrder
  alias Conductor.Core.Facts.Column
  alias Conductor.Inputs.Sensors
  alias Conductor.Runtime.StateKeeper

  @doc "One Poller pass for `card`."
  @spec tick(String.t()) :: term()
  def tick(card) do
    {:ok, column} = GitHost.column(card)
    :ok = StateKeeper.update(%Column{card: card, column: column})
    :ok = Sensors.GitHost.read(card)
    :ok = StateKeeper.update(%BuildOrder{order: [card]})
    Oban.drain_queue(queue: :default)
  end

  @doc "`n` Poller passes for `card`."
  @spec ticks(String.t(), pos_integer()) :: [term()]
  def ticks(card, n), do: for(_n <- 1..n, do: tick(card))

  @doc "Poller passes for `card` until a code review comment exists, at most `tries`."
  @spec tick_until_review(String.t(), pos_integer()) :: term()
  def tick_until_review(card, tries) do
    tick(card)
    if reviews(card) == [] and tries > 1, do: tick_until_review(card, tries - 1)
  end

  @doc "The code review comments on `card`, oldest first."
  @spec reviews(String.t()) :: [String.t()]
  def reviews(card) do
    {:ok, comments} = GitHost.comments(card)
    Enum.filter(comments, &(&1 =~ "<!-- code-review "))
  end
end
