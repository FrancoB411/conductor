defmodule Conductor.Core.Lifecycle.ValidSpec do
  @moduledoc """
  The walk of a Card whose text breaks no rule of `SpecValid` (conductor#199), for the tests of the Checks after
  `DraftToBuild`. `walk/3` puts an empty `:spec` Fact, unless the test's Facts name one, so the walk goes past
  `SpecValid` as it does for a Card whose text passes. Only the tests call it, so it lives here, not in lib/
  (docs/decisions/0016-no-test-helpers-in-lib.md).
  """

  alias Conductor.Core.Lifecycle

  @doc "The walk of `card` with `facts` and `saved`, with an empty `:spec` Fact unless `facts` names one."
  def walk(card, facts, saved), do: Lifecycle.walk(card, Map.put_new(facts, :spec, []), saved)
end
