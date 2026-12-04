defmodule Conductor.Core.Facts.Card do
  @moduledoc """
  A Fact the GitHost Sensor reads: the text of a Card (the body of its issue), the names of its labels, the time of
  the newest edit of its issue, and the state of its issue (`"open"` or `"closed"`; nil in a row saved before
  conductor#171), as the Git host gives it (guides/architecture/loop-and-state.md, section 3). The StateKeeper keeps the newest one as the Card's `:card` Fact,
  and the one of the Owner's move into Build as its `:approved` Fact (`Conductor.Core.Approval`).
  """

  @type t :: %__MODULE__{
          card: String.t(),
          body: String.t(),
          labels: [String.t()],
          updated_at: String.t() | nil,
          state: String.t() | nil
        }

  @enforce_keys [:card]
  defstruct [:card, body: "", labels: [], updated_at: nil, state: nil]
end
