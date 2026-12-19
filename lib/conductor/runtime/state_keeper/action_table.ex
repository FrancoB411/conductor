defmodule Conductor.Runtime.StateKeeper.ActionTable do
  @moduledoc """
  The helper of the StateKeeper that reads and writes the `actions` table, the Action log (conductor#59). Only the
  StateKeeper and its helpers call it: the StopRecorder, and `StateKeeper.PerformanceRecorder` for the starts of the
  merged Cards. So the StateKeeper stays the one owner of the table (guides/architecture/boundary.md, rule 11).

  No function raises. A failed read or write (a busy SQLite, for one) gives `:error` and one error line in the log
  (`StateKeeper.Safely`), so the StateKeeper goes on.

  A key that holds `#`, such as `conductor#59`, is a Card. The other keys, such as `roadmap` or an Account, are not.
  """

  import Ecto.Query, only: [from: 2]

  alias Conductor.Runtime.StateKeeper.Safely
  alias Conductor.Runtime.Storage.Action
  alias Conductor.Runtime.Storage.Repo

  @typedoc """
  One entry of the Action log, as ObanUniqueJob gives it, with the job's fingerprint (conductor#275) and args
  (conductor#491), which the table does not keep.
  """
  @type entry :: %{
          required(:card) => String.t(),
          required(:command) => String.t(),
          required(:reason) => String.t(),
          required(:result) => String.t(),
          optional(:fingerprint) => String.t() | nil,
          optional(:args) => map()
        }

  @doc "Writes `entry` at `at`, the time of the last Clock Fact."
  @spec write(entry(), DateTime.t()) :: :ok | :error
  def write(entry, at) do
    result =
      Safely.run("log #{entry.command} of #{entry.card}", fn ->
        Repo.insert!(
          struct!(Action, Map.put(Map.take(entry, [:card, :command, :reason, :result]), :at, at))
        )
      end)

    if result == :error, do: :error, else: :ok
  end

  @doc "The Action log of `card`, oldest first."
  @spec of_card(String.t()) :: {:ok, [Action.t()]} | :error
  def of_card(card) do
    Safely.run("read the Action log of #{card}", fn ->
      Repo.all(from(action in Action, where: action.card == ^card, order_by: action.id))
    end)
  end

  @doc """
  The start of each Card of `cards`, in one read, for the lead time of the Performance measures (conductor#581): its
  first `move_into_build` that is done, else, for a Card that the Owner dragged into Build, its first `start_engineer`
  that is done. A Card with neither has no start.
  """
  @spec starts([String.t()]) :: {:ok, %{String.t() => DateTime.t()}} | :error
  def starts(cards) do
    Safely.run("read the starts of the merged Cards", fn ->
      from(action in Action,
        where:
          action.card in ^cards and action.result == "done" and
            action.command in ["move_into_build", "start_engineer"],
        order_by: action.id,
        select: {action.card, action.command, action.at}
      )
      |> Repo.all()
      |> Enum.group_by(&elem(&1, 0), &Tuple.delete_at(&1, 0))
      |> Map.new(fn {card, entries} -> {card, start(entries)} end)
    end)
  end

  # The first move into Build of a Card's entries, else its first start of its Engineer.
  defp start(entries) do
    case List.keyfind(entries, "move_into_build", 0) do
      {_command, at} -> at
      nil -> entries |> hd() |> elem(1)
    end
  end

  @doc """
  Deletes every entry of a Card that is not one of `open` and whose newest entry is older than `oldest`, and each entry
  of a key that is not a Card when it is older than `oldest`.
  """
  @spec delete_old([String.t()], DateTime.t()) :: :ok | :error
  def delete_old(open, oldest) do
    closed =
      from(action in Action,
        where: like(action.card, "%#%") and action.card not in ^open,
        group_by: action.card,
        having: max(action.at) < ^oldest,
        select: action.card
      )

    result =
      Safely.run("delete the old Action log", fn ->
        Repo.transaction(fn ->
          Repo.delete_all(from(action in Action, where: action.card in subquery(closed)))

          Repo.delete_all(
            from(action in Action, where: not like(action.card, "%#%") and action.at < ^oldest)
          )
        end)
      end)

    if result == :error, do: :error, else: :ok
  end
end
