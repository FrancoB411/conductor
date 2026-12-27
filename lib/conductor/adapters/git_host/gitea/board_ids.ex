defmodule Conductor.Adapters.GitHost.Gitea.BoardIds do
  @moduledoc """
  The ids of the Board that the Gitea Adapter keeps between its calls (conductor#123,
  docs/decisions/20261227051141-the-gitea-adapter-keeps-the-ids-of-the-board.md): the path of the project, and the id and the title of each of its columns.
  The Adapter decides when it finds the Board again (`Conductor.Adapters.GitHost.Gitea`).

  This module keeps the ids in `:persistent_term`, because the Adapter reads them at each call and changes them seldom:
  the VM does one garbage collection of all its processes at a change. The ids are no state of a Card. After a restart,
  the next call finds the Board again. This module reads the age from the monotonic clock, so the age stays correct when
  a person changes the system time.

  **Bound:** one entry for each project that config names, under 1 kB, however many Cards run.

  **Remover:** the next search of the Adapter replaces the entry. The VM removes it when it stops.
  """

  @typedoc "The path of the Board project in Gitea's API, and its columns in the Board's order."
  @type board :: %{path: String.t(), columns: [%{String.t() => term()}]}

  @doc """
  The kept Board of the project titled `title` in the list of projects at `path`, or nil when none is kept or when it
  is `secs` seconds old or older.
  """
  @spec kept(String.t(), String.t(), non_neg_integer()) :: board() | nil
  def kept(path, title, secs) do
    case :persistent_term.get({__MODULE__, path, title}, nil) do
      {board, read_at} -> if now() - read_at < secs, do: board
      nil -> nil
    end
  end

  @doc "Keeps `board` as the Board of the project titled `title` in the list of projects at `path`, from now on."
  @spec keep(String.t(), String.t(), board()) :: :ok
  def keep(path, title, board),
    do: :persistent_term.put({__MODULE__, path, title}, {board, now()})

  defp now, do: System.monotonic_time(:second)
end
