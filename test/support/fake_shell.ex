defmodule Conductor.FakeShell do
  @moduledoc """
  The test Shell: an in-memory Shell Adapter (an `Agent`) that records each clone and each `tmux` session, and runs
  nothing. The tests name it as the Shell Adapter in config/test.exs, so the StartEngineer Command acts on it as it
  would on the machine.
  """

  # Its own top-level boundary: a test Shell implements the Shell Adapter, and nothing else calls it.
  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [{Conductor, :compile}, Conductor.Adapters],
    exports: []

  use Agent

  @behaviour Conductor.Adapters.Shell

  @spec start_link(term()) :: Agent.on_start()
  def start_link(_arg),
    do: Agent.start_link(fn -> %{clones: [], sessions: %{}} end, name: __MODULE__)

  @doc "Each clone, in order, as `{url, dir}`."
  @spec clones() :: [{String.t(), String.t()}]
  def clones, do: Agent.get(__MODULE__, &Enum.reverse(&1.clones))

  @doc "Each session that runs, by name, as `{dir, command}`."
  @spec sessions() :: %{String.t() => {String.t(), String.t()}}
  def sessions, do: Agent.get(__MODULE__, & &1.sessions)

  @impl true
  def session?(name), do: Agent.get(__MODULE__, &Map.has_key?(&1.sessions, name))

  @impl true
  def clone(url, dir), do: Agent.update(__MODULE__, &%{&1 | clones: [{url, dir} | &1.clones]})

  @impl true
  def start_session(name, dir, command),
    do: Agent.update(__MODULE__, &put_in(&1, [:sessions, name], {dir, command}))
end
