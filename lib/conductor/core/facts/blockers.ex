defmodule Conductor.Core.Facts.Blockers do
  @moduledoc """
  A Fact the GitHost Sensor reads (conductor#122; guides/architecture/card-lifecycle.md, section 3): the open Cards
  that one Card waits on, by the dependencies of its issue on the Git host, in any repo. Each blocker has its title,
  the Board column that holds it (nil for none), and the time it entered that column (nil when the Git host gives
  none). The StateKeeper keeps the list as the Card's `:blockers` Fact; the Check NoBlockers reads it, and the
  `blocked` Stop names each blocker (`Conductor.Core.Stops`).

  The `Dependencies` Fact holds no column and no time of a blocker, and the GitHost Sensor reads it on its own Poller,
  not with the Card, so it does not serve the Check.
  """

  @typedoc "One open Card that the Card waits on."
  @type blocker :: %{
          card: String.t(),
          title: String.t(),
          column: String.t() | nil,
          since: String.t() | nil
        }

  @type t :: %__MODULE__{card: String.t(), open: [blocker()]}

  @enforce_keys [:card]
  defstruct [:card, open: []]
end
