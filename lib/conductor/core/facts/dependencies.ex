defmodule Conductor.Core.Facts.Dependencies do
  @moduledoc """
  A Fact the GitHost Sensor reads for the roadmap (conductor#73; guides/architecture/loop-and-state.md, section 3):
  each open Card of the roadmap repo with its title and the open Cards it waits on, and the roadmap graph file as its
  branch holds it now, with the commit that last changed it (nil when the branch has no such file). It is a Fact of no
  one Card: the StateKeeper keeps the newest one.
  """

  alias Conductor.Core.Roadmap

  @type t :: %__MODULE__{
          cards: %{String.t() => Roadmap.card()},
          drawn: String.t(),
          commit: String.t() | nil
        }

  @enforce_keys [:cards]
  defstruct [:cards, :commit, drawn: ""]
end
