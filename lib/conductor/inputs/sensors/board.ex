defmodule Conductor.Inputs.Sensors.Board do
  @moduledoc """
  Reads the Owner's moves on the Board (guides/architecture/modules.md, section 1): the column of each Card, which it
  sends to the StateKeeper as a `Column` Fact. It reads through the GitHost Adapter and changes nothing.

  `read_all/0` is the board reconcile, which the Poller runs (guides/architecture/loop-and-state.md, section 6).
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

  Then it reads the column of each Card that the StateKeeper last saw in Build or Review and that left them, such as a
  Card that the Owner moved back to Draft, and sends that `Column` Fact too (conductor#98). It reads no other Card in
  Draft or Done (conductor#49).
  """
  @spec read_all() :: :ok
  def read_all do
    seen =
      for column <- @columns,
          {:ok, cards} = GitHost.cards_in(column),
          card <- cards do
        :ok = Sensors.GitHost.read(card)
        :ok = StateKeeper.update(%Column{card: card, column: column})
        card
      end

    Enum.each(StateKeeper.cards_in(@columns) -- seen, &read_left/1)
  end

  # The column of a Card that left Build and Review. A Card in no column of the Board gets no Fact.
  # shortcut: each tick reads the whole Board again for a Card that the Owner took off the Board, a `Column` Fact of
  # no column when a Card needs it (new Card).
  defp read_left(card) do
    case GitHost.column(card) do
      {:ok, column} when is_binary(column) ->
        :ok = StateKeeper.update(%Column{card: card, column: column})

      {:ok, nil} ->
        :ok

      {:error, :not_in_project} ->
        :ok
    end
  end
end
