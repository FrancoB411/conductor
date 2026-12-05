defmodule Conductor.Core.Lifecycle.Transition do
  @moduledoc """
  What each Transition module gives (guides/architecture/card-lifecycle.md, section 3): the Stage it moves a Card from,
  and its list of Checks, from cheapest to most expensive.
  """

  @callback from() :: Conductor.Core.Lifecycle.stage()
  @callback checks() :: [module()]
end
