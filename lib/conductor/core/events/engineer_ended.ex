defmodule Conductor.Core.Events.EngineerEnded do
  @moduledoc """
  The Event the StateKeeper publishes when the Engineer of a Card whose work goes on stops: the last `Engineers` Fact
  named it, and the new one does not (conductor#202). The Engineer exited, crashed or lost its session.

  `ended` names this end of the Engineer: the time of the last state line that the Engineers Sensor read for it, or
  `no-line` for an Engineer that wrote none. So the CommandPicker picks one removal of the `Building` label for each
  end, and a later Engineer of the same Card that ends gets its own (`Conductor.Core.CommandPicker.unlabel/1`).
  """

  @type t :: %__MODULE__{card: String.t(), ended: String.t()}

  @enforce_keys [:card, :ended]
  defstruct [:card, :ended]

  @doc """
  The Event of `card` when a new `Engineers` Fact says whether its Engineer runs (`now`) where the last said `was`, and
  `line_at` is the time of the last state line read for it, or nil: one `EngineerEnded` when the Engineer ran and runs
  no more while the Card's work goes on (`ended?` false). When the work ended, the Stop Command removes the label
  instead.
  """
  @spec of(String.t(), {boolean(), DateTime.t() | nil}, boolean(), boolean()) :: [t()]
  def of(card, {true, line_at}, false, false), do: [%__MODULE__{card: card, ended: key(line_at)}]
  def of(_card, _was, _now, _ended?), do: []

  defp key(nil), do: "no-line"
  defp key(%DateTime{} = at), do: DateTime.to_iso8601(at)
end
