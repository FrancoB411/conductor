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
  The first start of the Engineer of each Card of `cards`, in one read, for the measure `build_to_merge`
  (conductor#671): its first `start_engineer` that is done. A Card with none has no start.
  """
  @spec starts([String.t()]) :: {:ok, %{String.t() => DateTime.t()}} | :error
  def starts(cards) do
    Safely.run("read the starts of the merged Cards", fn ->
      from(action in Action,
        where:
          action.card in ^cards and action.result == "done" and action.command == "start_engineer",
        # The first start wins: Map.new keeps the last value of each key.
        order_by: [desc: action.id],
        select: {action.card, action.at}
      )
      |> Repo.all()
      |> Map.new()
    end)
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
