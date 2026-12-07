defmodule Conductor.Turns do
  @moduledoc """
  Whether each AI session is between turns: it ended its turn and waits for a prompt (conductor#121). The StateKeeper
  writes it from the hooks of each session (`Conductor.Core.EngineerState.between_turns?/1`), and the Commands read it
  before they type into a session: the notice of an Input, a Fresh Start and the TechLead's to-do list wait for the end
  of a turn (conductor#57, conductor#274, conductor#275).

  The Commands may not call the StateKeeper: Runtime runs the Commands, so a call back would close a loop of the
  groups (guides/architecture/modules.md). So the answer lives in a table of its own, as the secret of the tokens lives
  in `Conductor.Tokens`: an ETS table that the StateKeeper makes at its start and owns. Only its owner writes it; each
  process reads it. When the StateKeeper restarts, the table goes with it and starts empty: no session is between turns
  until its next hook, so a Command waits one more turn and types nothing into a working session.

  **Bound:** one row for each running AI session, the key and a boolean. **Remover:** the StateKeeper deletes the row of
  a session that ended (`delete/1`).
  """

  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [{Conductor, :compile}],
    exports: []

  @typedoc "An AI session: the Card of its Engineer, or `:tech_lead`."
  @type session :: String.t() | :tech_lead

  @doc "Makes the table, owned by the caller: only the StateKeeper calls it, once at its start."
  @spec new() :: :ok
  def new do
    _table = :ets.new(__MODULE__, [:named_table, :protected, read_concurrency: true])
    :ok
  end

  @doc "Writes whether `session` is between turns. Only the owner of the table may write it."
  @spec put(session(), boolean()) :: :ok
  def put(session, between?) do
    true = :ets.insert(__MODULE__, {session, between?})
    :ok
  end

  @doc "Deletes the row of `session`, whose session ended."
  @spec delete(session()) :: :ok
  def delete(session) do
    true = :ets.delete(__MODULE__, session)
    :ok
  end

  @doc "True when `session` ended its turn and waits for a prompt; false before its first hook and with no table."
  @spec between?(session()) :: boolean()
  def between?(session) do
    match?([{_session, true}], :ets.lookup(__MODULE__, session))
  rescue
    ArgumentError -> false
  end
end
