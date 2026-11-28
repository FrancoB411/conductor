defmodule Conductor.Core do
  @moduledoc """
  The pure functions that calculate decisions: the lifecycle, the CommandPicker, the Facts and the Events
  (guides/architecture/modules.md, section 5).

  Core calls no Adapter, no Sensor and no shell command (guides/architecture/boundary.md, rule 9). Core may call only
  the Authorizer.
  """

  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [{Conductor, :compile}, Conductor.Authorizer],
    dirty_xrefs: [Conductor.Adapters.Proof],
    exports: []
end
