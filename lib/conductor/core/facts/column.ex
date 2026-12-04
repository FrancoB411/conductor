defmodule Conductor.Core.Facts.Column do
  @moduledoc """
  A Fact the Board Sensor reads: the Board column of a Card (guides/architecture/loop-and-state.md, section 3). A
  column of nil says that the Owner took the Card off the Board (conductor#58).
  """

  @type t :: %__MODULE__{card: String.t(), column: String.t() | nil}

  @enforce_keys [:card, :column]
  defstruct [:card, :column]
end
