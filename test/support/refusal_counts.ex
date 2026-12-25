defmodule Conductor.Runtime.Storage.RefusalCounts do
  @moduledoc """
  The tests' view of the `refusals` table (conductor#761): the saved counts, and a database that refuses each write,
  each delete or each read of a count.

  It lives in `test/`, but its name is in the `Conductor.Runtime` boundary, as `Conductor.Runtime.Storage.TableHomes`
  is: the Boundary compiler lets only that boundary call `Repo`.
  """

  alias Conductor.Runtime.Storage.RefusalCount
  alias Conductor.Runtime.Storage.Repo

  @doc "The saved count of each `{day, hook, rule, role}`."
  def saved,
    do: Map.new(Repo.all(RefusalCount), &{{&1.day, &1.hook, &1.rule, &1.role}, &1.count})

  @doc "The database refuses each write of a count, until `allow_writes/0`."
  def refuse_writes do
    Repo.query!(
      "create trigger refuse_counts before insert on refusals " <>
        "begin select raise(abort, 'the test refuses this write'); end"
    )

    :ok
  end

  @doc "The database takes each write of a count again."
  def allow_writes do
    Repo.query!("drop trigger refuse_counts")
    :ok
  end

  @doc "The database refuses each delete of a count, until `allow_deletes/0`."
  def refuse_deletes do
    Repo.query!(
      "create trigger refuse_deletes before delete on refusals " <>
        "begin select raise(abort, 'the test refuses this delete'); end"
    )

    :ok
  end

  @doc "The database takes each delete of a count again."
  def allow_deletes do
    Repo.query!("drop trigger refuse_deletes")
    :ok
  end

  @doc "The database refuses each read of a count until the end of the test: the table has another name."
  def refuse_reads do
    Repo.query!("alter table refusals rename to refusals_away")
    :ok
  end
end
