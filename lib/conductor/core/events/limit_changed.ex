defmodule Conductor.Core.Events.LimitChanged do
  @moduledoc """
  The Event the StateKeeper publishes when the Engineer limit follows the change failure rate (conductor#203;
  `Conductor.Core.EngineerLimit.follow/3`): the limit before and after, the week whose rate moved it, and the sentence
  that tells the Owner why. The limit moves once in each week, so the Owner sees one Event for each move, never one for
  each pass. It goes to the subscribers only, such as the Controls page; it picks no Command.
  """

  @type t :: %__MODULE__{
          from: pos_integer(),
          to: pos_integer(),
          period: String.t(),
          text: String.t()
        }

  @enforce_keys [:from, :to, :period, :text]
  defstruct [:from, :to, :period, :text]
end
