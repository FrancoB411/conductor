defmodule Conductor.Core.Facts.BuildOrder do
  @moduledoc """
  A Fact the Board Sensor reads at each board reconcile (conductor#203): the Cards of the Build column in the Owner's
  Board order, the top Card first. The StateKeeper keeps the newest one in memory only, and gives the next Engineer to
  the top waiting Card of it (guides/architecture/card-lifecycle.md, "Which Card is next for an Engineer"). After a restart
  the first reconcile sends it again.
  """

  @type t :: %__MODULE__{order: [String.t()]}

  @enforce_keys [:order]
  defstruct [:order]
end
