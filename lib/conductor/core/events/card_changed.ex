defmodule Conductor.Core.Events.CardChanged do
  @moduledoc """
  The Event the StateKeeper publishes when the walk of a Card's Transitions gives a new result
  (guides/architecture/loop-and-state.md, section 5). It holds the Card's Stage, the fix Command of the Check that
  stops the Card (nil when none does, or when that Check has no fix), the fingerprint of that fix's input, the
  Board column of the Card (nil before the Board Sensor reads it), the newest commit of its pull request, which the
  merge names (nil before the Card has one), and the commits of its pull request on which CI
  failed, oldest first. The StateKeeper publishes it too when CI fails on a new commit, with no change of the walk.

  `again` is the time, in Unix seconds as text, of the newest request of the Owner or the TechLead to run the Check
  that stops the Card again (conductor#204), or nil. The CommandPicker joins it to the fingerprint of the fix, so
  ObanUniqueJob runs the fix once more.
  """

  alias Conductor.Core.Lifecycle

  @type t :: %__MODULE__{
          card: String.t(),
          stage: Lifecycle.stage(),
          fix: atom() | nil,
          fingerprint: String.t() | nil,
          column: String.t() | nil,
          head: String.t() | nil,
          failed_commits: [String.t()],
          again: String.t() | nil
        }

  @enforce_keys [:card, :stage]
  defstruct [:card, :stage, :fix, :fingerprint, :column, :head, :again, failed_commits: []]
end
