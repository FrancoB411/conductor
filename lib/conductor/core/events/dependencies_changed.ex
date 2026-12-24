defmodule Conductor.Core.Events.DependenciesChanged do
  @moduledoc """
  The Event the StateKeeper publishes when the `Dependencies` Fact changes (conductor#73): a dependency changed, a Card
  opened or closed, or the roadmap graph file on its branch changed. It holds that Fact, so the CommandPicker can draw
  the graph and compare it with the file on its branch.

  `first?` is true for the first `Dependencies` Fact since the start: the milestones were unknown before it, so the
  Progress page loads again at this Event (conductor#745).
  """

  alias Conductor.Core.Facts.Dependencies

  @type t :: %__MODULE__{dependencies: Dependencies.t(), first?: boolean()}

  @enforce_keys [:dependencies]
  defstruct [:dependencies, first?: false]
end
