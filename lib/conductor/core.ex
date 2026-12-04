defmodule Conductor.Core do
  @moduledoc """
  The pure functions that calculate decisions: the lifecycle, the CommandPicker, the Facts and the Events
  (guides/architecture/modules.md, section 5).

  Core calls no Adapter, no Sensor and no shell command (guides/architecture/boundary.md, rule 9). Core calls no other
  group: it runs no Command, so it never asks the Authorizer (rule 2).
  """

  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [{Conductor, :compile}],
    # The Events and the Facts are structs that pass between the groups, so Core exports each of them (Boundary's mass
    # export, as for Ecto schemas).
    exports: [
      {CodeReview, :all},
      CommandNames,
      CommandPicker,
      Lifecycle,
      Approval,
      Stops,
      ToDo,
      {Events, :all},
      {Facts, :all}
    ]
end
