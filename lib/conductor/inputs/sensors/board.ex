defmodule Conductor.Inputs.Sensors.Board do
  @moduledoc """
  Reads the Owner's moves on the Board (guides/architecture/modules.md, section 1): the column of each Card, which it
  sends to the StateKeeper as a `Column` Fact. It reads through the GitHost Adapter and changes nothing.

  `read_all/0` is the board reconcile, which the Poller runs (guides/architecture/loop-and-state.md, section 6).
  `read/1` reads one Card at once, when a webhook of Gitea names it (conductor#97). The webhook is only a signal: the
  Sensor reads the Card from Gitea itself, so a forged or old webhook puts no wrong Fact into the StateKeeper.
  """

  alias Conductor.Adapters.GitHost
  alias Conductor.Core.Facts.Column
  alias Conductor.Inputs.Sensors
  alias Conductor.Runtime.StateKeeper

  # The columns whose Cards the reconcile reads: a Card in Draft waits for the Owner, and a Card in Done is finished.
  @columns ["Build", "Review"]

  @doc """
  Reads each Card of the Build and Review columns: the GitHost Sensor reads its pull request, then the Card's `Column`
  Fact goes to the StateKeeper. The pull request comes first: a Card new to the StateKeeper then has its pull request
  when its column arrives, so no walk of a Card with a pull request stops for want of one, and no Engineer starts for
  it. A Gitea error stops the run; the next tick reads the board again.
  """
  @spec read_all() :: :ok
  def read_all do
    for column <- @columns,
        {:ok, cards} = GitHost.cards_in(column),
        card <- cards do
      :ok = Sensors.GitHost.read(card)
      :ok = StateKeeper.update(%Column{card: card, column: column})
    end

    :ok
  end

  @doc """
  Reads one Card, as the reconcile reads each Card: its pull request, then its column. Gives the error of the GitHost
  Adapter, such as `{:error, :not_in_project}` for a Card that is not on the Board, and then sends no Fact.
  """
  @spec read(String.t()) :: :ok | {:error, term()}
  def read(card) do
    with {:ok, column} <- GitHost.column(card),
         :ok <- Sensors.GitHost.read(card),
         do: StateKeeper.update(%Column{card: card, column: column})
  end
end
