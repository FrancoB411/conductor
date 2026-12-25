defmodule Conductor.Runtime.StateKeeper.SessionIds do
  @moduledoc """
  The helper of `StateKeeper.SessionStates` that tells a late hook of an older AI session from a hook of the session that
  runs now (conductor#764). An `EngineerHook` Fact names only the Card, and each session of a Card has the same name. So
  it reads `session_id`, the id that the AI Coding Tool gives each session.

  A session ends at its `SessionEnd` Fact, at an `Engineers` Fact that does not name it, or at the first hook of another
  id. In the 10 seconds after that end, each hook of its id is late. The hook script waits 2 seconds at most for the API
  (`hook_secs` of the config), so a later hook of that id is of a session that goes on. A `SessionStart` is never late:
  a person can resume an old session.

  The `SessionEnd` Fact names only the Card, and it can arrive after the first hook of the newer session. So an end less
  than 10 seconds after another id took over is the end of that older session, and the newer one goes on. When the newer
  one really ended so soon, the next `Engineers` Fact ends it.

  It keeps the ids in memory only: after a restart of Conductor, it learns the id of each session from its next hook.

  **Bound:** two ids for each running session. **Remover:** each `Engineers` Fact removes the ids of each session that
  does not run and ended 10 seconds ago or more (`keep_running/3`).
  """

  alias Conductor.Core.Facts.EngineerHook

  # The seconds after the end of a session in which its hooks can still arrive.
  @late 10

  @typedoc "By session: the id that runs now, or nil, and the id that ended last with the time of its end, or nil."
  @type t :: %{
          EngineerHook.session() => %{
            now: String.t() | nil,
            ended: {String.t(), DateTime.t()} | nil
          }
        }

  @doc "Takes the id of `hook`, at its time: `:late` for a hook of a session that ended, else the new ids."
  @spec take(t(), EngineerHook.t()) :: {:ok, t()} | :late
  def take(ids, %EngineerHook{session_id: nil}), do: {:ok, ids}

  def take(ids, %EngineerHook{session: session, session_id: id, at: at, hook: hook}) do
    case ids[session] do
      %{ended: {^id, ended_at}} = known ->
        if hook != "SessionStart" and late?(ended_at, at),
          do: :late,
          else: {:ok, Map.put(ids, session, start(known, id, at))}

      known ->
        {:ok, Map.put(ids, session, start(known, id, at))}
    end
  end

  @doc """
  Marks that the session of `session` ended at `now`, a `SessionEnd` Fact. An end just after a newer session took over
  is the end of the older one, and changes nothing.
  """
  @spec ended(t(), EngineerHook.session(), DateTime.t() | nil) :: t()
  def ended(ids, _session, nil), do: ids

  def ended(ids, session, now) do
    case ids[session] do
      %{ended: {_older, ended_at}} = known ->
        if late?(ended_at, now), do: ids, else: Map.put(ids, session, stop(known, now))

      nil ->
        ids

      known ->
        Map.put(ids, session, stop(known, now))
    end
  end

  @doc """
  Ends each session that is not in `running` at `now`, and removes the ids of each one whose hooks can no longer be
  late.
  """
  @spec keep_running(t(), [EngineerHook.session()], DateTime.t() | nil) :: t()
  def keep_running(ids, _running, nil), do: ids

  def keep_running(ids, running, now) do
    (Map.keys(ids) -- running)
    |> Enum.reduce(ids, fn session, ids -> Map.update!(ids, session, &stop(&1, now)) end)
    |> Map.reject(fn {_session, known} -> known.now == nil and over?(known.ended, now) end)
  end

  # The ids once the session that runs ended at `now`.
  defp stop(%{now: nil} = known, _now), do: known
  defp stop(%{now: id}, now), do: %{now: nil, ended: {id, now}}

  # The ids once a hook of `id` came at `at`: another id before it ended then, and a resumed `id` has no end.
  defp start(nil, id, _at), do: %{now: id, ended: nil}
  defp start(%{now: id} = known, id, _at), do: known
  defp start(%{now: nil, ended: {id, _ended_at}}, id, _at), do: %{now: id, ended: nil}
  defp start(%{now: nil} = known, id, _at), do: %{known | now: id}
  defp start(%{now: before}, id, at), do: %{now: id, ended: {before, at}}

  defp late?(ended_at, at), do: DateTime.diff(at, ended_at) < @late

  defp over?({_id, ended_at}, now), do: not late?(ended_at, now)
end
