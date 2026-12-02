defmodule Conductor.Core.Facts.Card do
  @moduledoc """
  A Fact the GitHost Sensor reads: the text of a Card (the body of its issue) and the names of its labels
  (guides/architecture/loop-and-state.md, section 3). The StateKeeper keeps the newest one as the Card's `:card` Fact,
  and the one of the Owner's move into Build as its `:approved` Fact (`Conductor.Core.Approval`).
  """

  @type t :: %__MODULE__{card: String.t(), body: String.t(), labels: [String.t()]}

  @enforce_keys [:card]
  defstruct [:card, body: "", labels: []]
end
