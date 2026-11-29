defmodule Conductor.Core.Events.CardChanged do
  @moduledoc """
  The Event the StateKeeper publishes when the walk of a Card's Transitions gives a new result
  (guides/architecture/loop-and-state.md, section 5). It holds the Card's Stage, the fix Command of the CheckStep that
  stops the Card (nil when none does, or when that CheckStep has no fix), and the fingerprint of that fix's input.
  """

  alias Conductor.Core.Lifecycle

  @type t :: %__MODULE__{
          card: String.t(),
          stage: Lifecycle.stage(),
          fix: atom() | nil,
          fingerprint: String.t() | nil
        }

  @enforce_keys [:card, :stage]
  defstruct [:card, :stage, :fix, :fingerprint]
end
