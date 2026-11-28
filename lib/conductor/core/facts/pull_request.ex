defmodule Conductor.Core.Facts.PullRequest do
  @moduledoc """
  A Fact the GitHost Sensor reads: the pull request of a Card, its newest commit (`head`), its CI result and whether
  it is merged (guides/architecture/loop-and-state.md, section 3). `number` is nil while the Card has no pull request.
  """

  @type t :: %__MODULE__{
          card: String.t(),
          number: pos_integer() | nil,
          head: String.t() | nil,
          ci: String.t() | nil,
          merged: boolean()
        }

  @enforce_keys [:card]
  defstruct [:card, :number, :head, :ci, merged: false]
end
