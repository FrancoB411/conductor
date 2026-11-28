defmodule Conductor.Core.Facts.Column do
  @moduledoc "A Fact the Board Sensor reads: the Board column of a Card (guides/architecture/loop-and-state.md, section 3)."

  @type t :: %__MODULE__{card: String.t(), column: String.t()}

  @enforce_keys [:card, :column]
  defstruct [:card, :column]
end
