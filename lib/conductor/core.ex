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
    exports: [
      CommandNames,
      CommandPicker,
      Lifecycle,
      Events.CardChanged,
      # The Facts are plain data that the Sensors build and the StateKeeper keeps: the namespace goes out whole.
      {Facts, :all},
      Stops
    ]
end
