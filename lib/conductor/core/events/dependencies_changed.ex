defmodule Conductor.Core.Events.DependenciesChanged do
  @moduledoc """
  The Event the StateKeeper publishes when the `Dependencies` Fact changes (conductor#73): a dependency changed, a Card
  opened or closed, or the roadmap graph file on its branch changed. It holds that Fact, so the CommandPicker can draw
  the graph and compare it with the file on its branch.
  """

  alias Conductor.Core.Facts.Dependencies

  @type t :: %__MODULE__{dependencies: Dependencies.t()}

  @enforce_keys [:dependencies]
  defstruct [:dependencies]
end
