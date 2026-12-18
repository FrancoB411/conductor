defmodule Conductor.Runtime.StateKeeper.Stops do
  @moduledoc """
  The read of the Stops of a Card, for the tests of conductor#53. It calls `StateKeeper.stops_of/1`: the StateKeeper,
  the one owner of the `stops` table (guides/architecture/boundary.md, rule 11), reads the table in its own process, so
  the caller never calls `Repo`. The StateKeeper writes the Stops of a Clock Fact before it takes the next call, so the
  read sees them. A failed read gives `{:error, reason}`, so a caller never crashes on it. The tests of conductor#53 read
  the Stops of a Card through it, and the Punch list of the API reads every Stop through the StateKeeper
  (conductor#94).

  `shipped/1` reads the state of a merged Card that no Stop holds: the result of its Check `Shipped`, with the word of
  the status pill that it gives the Card (conductor#514), for the `card` query.
  """

  alias Conductor.Core.Stops
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.Storage.Stop

  @doc "The Stops of `card`, the oldest start first, with the open Stop last; `{:error, reason}` when the read fails."
  @spec of_card(String.t()) :: {:ok, [Stop.t()]} | {:error, term()}
  def of_card(card), do: StateKeeper.stops_of(card)

  @doc """
  The result of the Check `Shipped` of the merged `card` (`StateKeeper.shipped/1`) as text, with the word of the status
  pill that it gives the Card: `Deploying` while it waits, `Shipped` when it passes, and `Done` when it fails, as a Card
  in Done with the warning on it. Nil before the merge, and when the StateKeeper holds no result of it.
  """
  @spec shipped(String.t()) :: %{result: String.t(), pill: String.t()} | nil
  def shipped(card), do: card |> StateKeeper.shipped() |> pill()

  defp pill(nil), do: nil

  defp pill(result) do
    {word, _kind} = Stops.pill(state(result))
    %{result: Atom.to_string(result), pill: word}
  end

  defp state(:wait), do: :deploying
  defp state(:pass), do: :shipped
  defp state(:fail), do: :done
end
