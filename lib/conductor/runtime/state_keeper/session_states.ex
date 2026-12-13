defmodule Conductor.Runtime.StateKeeper.SessionStates do
  @moduledoc """
  The helper of `StateKeeper.StopRecorder` that keeps the state of each running AI session from its hooks, an
  `Engineer` by session: the Card of an Engineer, or `:tech_lead` (conductor#121). Only the StopRecorder calls it, in
  the StateKeeper's process.

  Each `EngineerHook` Fact gets the next sequence number of its session, and `Conductor.Core.EngineerState` gives the
  new state. It writes into `Conductor.Turns` whether each session is between turns, for the Commands; it makes that
  table when the StateKeeper starts (`new/0`), so the StateKeeper owns it.

  It saves each state that a hook changes in the `session_states` table, through `StateKeeper.SessionTable`, and reads
  them back when the StateKeeper starts. So a restart of Conductor, such as a Deploy, keeps the state of each session,
  and of each open Stop that the state gives: an idle Engineer sends no hook until its next prompt. A hook that changes
  only the sequence number writes no row, so after a restart the numbers count on from the last state that a hook
  changed.

  **Bound:** one state for each running session. **Remover:** the `SessionEnd` Fact of a Card removes its state
  (`forget/2`), and an `Engineers` Fact removes the state of each session that no longer runs (`keep_running/2`).
  """

  alias Conductor.Core.EngineerState
  alias Conductor.Core.Facts.Engineer
  alias Conductor.Core.Facts.EngineerHook
  alias Conductor.Runtime.StateKeeper.SessionTable
  alias Conductor.Turns

  @typedoc "The state of each running session, by session."
  @type t :: %{EngineerHook.session() => Engineer.t()}

  @doc """
  The saved state of each session, read back from the `session_states` table, or none when the read fails. Makes the
  table of `Conductor.Turns`, owned by the caller, the StateKeeper, and fills it from those states.
  """
  @spec new() :: t()
  def new do
    :ok = Turns.new()

    states =
      case SessionTable.all() do
        {:ok, states} -> states
        :error -> %{}
      end

    for {session, state} <- states,
        do: :ok = Turns.put(session, EngineerState.between_turns?(state))

    states
  end

  @doc "Records `hook` in the state of its session, and gives the hook with its sequence number."
  @spec record(t(), EngineerHook.t()) :: {t(), EngineerHook.t()}
  def record(states, %EngineerHook{session: session} = hook) do
    before = states[session]
    hook = %{hook | seq: if(before, do: before.seq, else: 0) + 1}
    engineer = EngineerState.next(before, hook)
    :ok = Turns.put(session, EngineerState.between_turns?(engineer))
    if changed?(before, engineer), do: SessionTable.put(session, engineer)
    {Map.put(states, session, engineer), hook}
  end

  @doc "Removes the state of `session`, whose session ended."
  @spec forget(t(), EngineerHook.session()) :: t()
  def forget(states, session) do
    :ok = Turns.delete(session)
    if Map.has_key?(states, session), do: SessionTable.delete(session)
    Map.delete(states, session)
  end

  @doc """
  Keeps the state of each session that an `Engineers` Fact names as running only, the TechLead's too, and removes every
  other. Gives the states and the state of the TechLead's running session, as `Conductor.Core.ToDoReads` reads it: an
  `Engineer` of the key `tech-lead`, or nil.
  """
  @spec keep_running(t(), %{
          required(:engineers) => [Engineer.t()],
          optional(:tech_lead) => term()
        }) ::
          {t(), Engineer.t() | nil}
  def keep_running(states, %{engineers: engineers} = fact) do
    tech_lead? = Map.get(fact, :tech_lead) == :running

    running =
      for(engineer <- engineers, do: engineer.card) ++ if(tech_lead?, do: [:tech_lead], else: [])

    states = Enum.reduce(Map.keys(states) -- running, states, &forget(&2, &1))
    {states, if(tech_lead?, do: tech_lead(states))}
  end

  @doc """
  The running Engineers `engineers` of an `Engineers` Fact, each with the state of its session. An Engineer whose
  session sent no hook yet stays as the Fact gives it.
  """
  @spec with_states(t(), [Engineer.t()]) :: [Engineer.t()]
  def with_states(states, engineers) do
    for engineer <- engineers do
      case states[engineer.card] do
        nil -> engineer
        state -> %{state | card: engineer.card, session: engineer.session}
      end
    end
  end

  @doc """
  The text of the TechLead's last reply while its session state is `Stop` (conductor#461), or nil: while it works,
  asks in a dialog, or sent no hook. The state comes from the `EngineerHook` Fact of the `Stop`, saved in the
  `session_states` table, so a restart keeps it.
  """
  @spec last_reply(t()) :: String.t() | nil
  def last_reply(%{tech_lead: %Engineer{hook: "Stop", text: text}}), do: text
  def last_reply(_states), do: nil

  # A hook that changes only the sequence number writes no row.
  defp changed?(nil, _engineer), do: true
  defp changed?(before, engineer), do: %{before | seq: 0} != %{engineer | seq: 0}

  defp tech_lead(%{tech_lead: state}), do: %{state | card: "tech-lead", session: "tech-lead"}
  defp tech_lead(_states), do: nil
end
