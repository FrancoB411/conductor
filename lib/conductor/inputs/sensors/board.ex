defmodule Conductor.Inputs.Sensors.Board do
  @moduledoc """
  Reads the Owner's moves on the Board (guides/architecture/modules.md, section 1): the column of each Card, which it
  sends to the StateKeeper as a `Column` Fact. It reads through the GitHost Adapter and changes nothing.

  `read_all/0` is the board reconcile, which the Poller runs (guides/architecture/loop-and-state.md, section 6).
  `read/1` reads one Card at once, when a webhook of Gitea names it (conductor#97). The webhook is only a signal: the
  Sensor reads the Card from Gitea itself, so a forged or old webhook puts no wrong Fact into the StateKeeper.
  """

  alias Conductor.Adapters.GitHost
  alias Conductor.Core.CommandPicker
  alias Conductor.Core.Facts.BuildOrder
  alias Conductor.Core.Facts.Column
  alias Conductor.Inputs.Sensors
  alias Conductor.Runtime.StateKeeper

  # The columns whose Cards the reconcile reads, from the one column list of the CommandPicker (conductor#587): a Card
  # in Draft waits for the Owner, and a Card in Done is finished.
  @columns CommandPicker.columns(:build, :review)

  @doc """
  Reads each Card of the Build and Review columns: the GitHost Sensor reads its pull request, then the Card's `Column`
  Fact goes to the StateKeeper. Then the Cards of the Build column, in the Owner's Board order, go to the StateKeeper as
  one `BuildOrder` Fact, so the top waiting Card gets the next Engineer (conductor#203). The pull request comes first: a Card new to the StateKeeper then has its pull request
  when its column arrives, so no walk of a Card with a pull request stops for want of one, and no Engineer starts for
  it. A Gitea error stops the run; the next tick reads the board again.

  Then `read/1` reads each Card that the StateKeeper last saw in Build or Review and that left them, such as a Card that
  the Owner moved back to Draft or into Done (conductor#98), and each Card whose Engineer runs or whose Stop is open and
  that the StateKeeper does not hold, such as after a start with no saved copy (conductor#541, conductor#542). So only
  Gitea's answer ends that Engineer or that Stop.
  A Card that the Owner took off the Board gets a `Column` Fact of no column, so the StateKeeper ends its work and no
  longer names it in Build or Review (conductor#58). Any other Gitea error stops the run, as above. It reads no other
  Card in Draft or Done (conductor#49).

  The Card of an Engineer comes from its session name, which holds the repo in lowercase. So a Card of Build or Review
  that the read of those columns named, with any capitals, is not read again under the lowercase name.
  """
  @spec read_all() :: :ok
  def read_all do
    columns =
      for column <- @columns do
        {:ok, cards} = GitHost.cards_in(column)
        Enum.each(cards, &report(&1, column))
        {column, cards}
      end

    :ok = StateKeeper.update(%BuildOrder{order: columns |> List.keyfind!("Build", 0) |> elem(1)})
    read_all_left(Enum.flat_map(columns, &elem(&1, 1)))
  end

  # Reads each Card that the StateKeeper names (`StateKeeper.cards_in/1`) and that the read of Build and Review did
  # not name, `seen`, compared without case (see `read_all/0`).
  defp read_all_left(seen) do
    seen = MapSet.new(seen, &String.downcase/1)

    StateKeeper.cards_in(@columns)
    |> Enum.reject(&MapSet.member?(seen, String.downcase(&1)))
    |> Enum.each(&read_left/1)
  end

  defp read_left(card) do
    case read(card) do
      :ok -> :ok
      {:error, :not_in_project} -> StateKeeper.update(%Column{card: card, column: nil})
    end
  end

  # The pull request first, then the column (see `read_all/0`).
  defp report(card, column) do
    :ok = Sensors.GitHost.read(card)
    :ok = StateKeeper.update(%Column{card: card, column: column})
  end

  @doc """
  Reads one Card: its column first. A Card in Draft gets its `Column` Fact alone and at once: the Owner's move back to
  Draft stops the Card, so no newer pull request, such as one with a green CI, may first walk the Card on its old
  column and merge it (conductor#98). A Card in another column gets its pull request first, then its `Column` Fact, as
  the reconcile reads each Card, so a Card that the Owner merged and moved into Done reaches Done. Gives the error of
  the GitHost Adapter, such as `{:error, :not_in_project}` for a Card that is not on the Board, and then sends no Fact.
  """
  @spec read(String.t()) :: :ok | {:error, term()}
  def read(card) do
    case GitHost.column(card) do
      {:ok, "Draft"} -> StateKeeper.update(%Column{card: card, column: "Draft"})
      {:ok, column} -> report(card, column)
      error -> error
    end
  end
end
