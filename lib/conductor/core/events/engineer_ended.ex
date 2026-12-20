defmodule Conductor.Core.Events.EngineerEnded do
  @moduledoc """
  The Event the StateKeeper publishes at each `Engineers` Fact for each Card in Build or Review whose work goes on,
  when no Engineer of the Card runs and no Command of it is in flight (conductor#202, conductor#538). The Engineer
  exited, crashed, lost its session, ended while Conductor was down, or never started.

  It is a level, not a change: each Poller pass reads it again from the Facts, so a restart of Conductor gives the same
  Events (guides/architecture/loop-and-state.md). A Command in flight, such as a `RestartEngineer` that ended the
  session and has not started the new one, holds the Event back: only a start adds the `Building` label.

  `ended` is the time of the newest change of the Card's issue, as the Card Fact gives it, or `no-read` for a Card with
  no such time. So the CommandPicker picks one removal of the `Building` label for each change of the issue
  (`Conductor.Core.CommandPicker.unlabel/1`), and ObanUniqueJob drops the repeats of the later passes. The removal
  does nothing when the label is off.
  """

  alias Conductor.Core.CommandPicker
  alias Conductor.Core.Work

  @type t :: %__MODULE__{card: String.t(), ended: String.t()}

  @enforce_keys [:card, :ended]
  defstruct [:card, :ended]

  # The columns of a Card whose Engineer works, from the one column list of the CommandPicker (conductor#587).
  @columns CommandPicker.columns(:build, :review)

  @doc """
  The Event of `card`, with its `facts` and `walk`, when an `Engineers` Fact says whether its Engineer runs
  (`running?`) and the StateKeeper says whether a Command of the Card is in flight (`acting?`): one `EngineerEnded`
  when the Card is in Build or Review, its work goes on, no Engineer runs and no Command is in flight. When the work
  ended, the Stop Command removes the label instead.
  """
  @spec of(String.t(), {map() | nil, map() | nil}, boolean(), boolean()) :: [t()]
  def of(card, {%{column: column} = facts, walk}, false, false) when column in @columns do
    if Work.over?(facts, walk), do: [], else: [%__MODULE__{card: card, ended: key(facts)}]
  end

  def of(_card, _facts_and_walk, _running?, _acting?), do: []

  defp key(%{card: %{updated_at: at}}) when is_binary(at), do: at
  defp key(_facts), do: "no-read"
end
