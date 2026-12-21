defmodule Conductor.Runtime.StateKeeper.Grants do
  @moduledoc """
  The store of the Facts of an Account: each grant of the Owner and each use of a grant, in the `grants` and
  `grant_uses` tables (guides/architecture/tool-policy.md, section 4; conductor#72). Only the StateKeeper calls it,
  inside its own process, so two uses of one grant never count at once (guides/architecture/boundary.md, rule 11).

  A grant ends at the first of four events, and `ended_why` names it: `count`, `time`, `withdraw` or `done`. Its row
  stays, so the record shows every grant and every use. Each time is Unix seconds from the caller, which reads the
  Clock.
  """

  import Ecto.Query, only: [from: 2]

  alias Conductor.Runtime.Storage.Grant
  alias Conductor.Runtime.Storage.GrantUse
  alias Conductor.Runtime.Storage.Repo
  alias Ecto.Changeset

  @typedoc "One grant, as the `grants` table holds it."
  @type grant :: Grant.t()

  @doc "Records a new grant with `fields`, granted at `at`."
  @spec grant(map(), integer()) :: {:ok, Grant.t()}
  def grant(fields, at), do: Repo.insert(struct(Grant, Map.put(fields, :granted_at, at)))

  @doc "The live grants of `account` at `at`, and those whose time limit passed, which end now."
  @spec live(String.t(), integer()) :: {[Grant.t()], [Grant.t()]}
  def live(account, at) do
    {live, late} = account |> open() |> Enum.split_with(&(&1.expires_at > at))
    {live, Enum.map(late, &finish(&1, at, "time"))}
  end

  @doc "Records one use of grant `id` for `call` at `at`, and gives the grant after it: ended when no use is left."
  @spec use(integer(), %{tool: String.t(), command: String.t()}, integer()) :: Grant.t()
  def use(id, call, at) do
    grant = Repo.get!(Grant, id)
    Repo.insert!(%GrantUse{grant_id: id, tool: call.tool, command: call.command, used_at: at})
    used = Repo.update!(Changeset.change(grant, count: grant.count - 1))
    if used.count > 0, do: used, else: finish(used, at, "count")
  end

  @doc """
  Gives back the grant that a stopped move into Build spent (conductor#675): `run` is one run of a Command, as
  ObanUniqueJob writes it into the Action log, and its args carry the id of the grant. A stopped move did not move its
  Card, as the Board refused it, so the grant is live again at `at`, with its first time limit. A grant whose time ran
  out, a grant that the Owner withdrew, and a grant of a Card that has another live grant stay ended. Each other run
  changes nothing, and a failed move keeps its rule: Oban tries it again.
  """
  @spec give_back(map(), integer() | nil) :: :ok
  def give_back(
        %{command: "move_into_build", result: "stopped: " <> _why, args: %{"grant" => id}},
        at
      )
      when is_integer(id) and is_integer(at) do
    with %Grant{ended_why: "count", expires_at: expires_at} = grant when expires_at > at <-
           Repo.get(Grant, id),
         false <-
           Enum.any?(open(grant.account), &(&1.rule == grant.rule and &1.card == grant.card)) do
      Repo.update!(Changeset.change(grant, count: grant.count + 1, ended_at: nil, ended_why: nil))
    end

    :ok
  end

  def give_back(_run, _at), do: :ok

  @doc "Ends every live grant of `account` at `at`, as the Owner's withdraw, and gives them."
  @spec withdraw(String.t(), integer()) :: [Grant.t()]
  def withdraw(account, at), do: Enum.map(open(account), &finish(&1, at, "withdraw"))

  @doc """
  Ends each live grant for `card`, which reached Done. The StateKeeper has no time of the Clock yet, so the end has no
  time.
  """
  @spec end_card(String.t()) :: :ok
  def end_card(card) do
    Repo.update_all(from(g in Grant, where: g.card == ^card and is_nil(g.ended_why)),
      set: [ended_why: "done"]
    )

    :ok
  end

  # The grants of `account` that have not ended, oldest first. The system Scope has no Account, so it has no grants.
  defp open(nil), do: []

  defp open(account),
    do:
      Repo.all(
        from(g in Grant,
          where: g.account == ^account and is_nil(g.ended_why) and g.count > 0,
          order_by: g.id
        )
      )

  defp finish(grant, at, why),
    do: Repo.update!(Changeset.change(grant, ended_at: at, ended_why: why))
end
