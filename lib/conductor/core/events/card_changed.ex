defmodule Conductor.Core.Events.CardChanged do
  @moduledoc """
  The Event the StateKeeper publishes when the walk of a Card's Transitions gives a new result
  (guides/architecture/loop-and-state.md, section 5). It holds the Card's Stage, the fix Command of the CheckStep that
  stops the Card (nil when none does, or when that CheckStep has no fix), the fingerprint of that fix's input, and the
  Board column of the Card (nil before the Board Sensor reads it).
  """

  alias Conductor.Core.Lifecycle

  @type t :: %__MODULE__{
          card: String.t(),
          stage: Lifecycle.stage(),
          fix: atom() | nil,
          fingerprint: String.t() | nil,
          column: String.t() | nil
        }

  @enforce_keys [:card, :stage]
  defstruct [:card, :stage, :fix, :fingerprint, :column]
end
