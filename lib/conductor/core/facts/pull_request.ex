defmodule Conductor.Core.Facts.PullRequest do
  @moduledoc """
  A Fact the GitHost Sensor reads: the pull request of a Card, its newest commit (`head`), its CI result, whether it
  is merged, and the paths of the files it changes (`files`) (guides/architecture/loop-and-state.md, section 3).
  `number` is nil while the Card has no pull request.
  """

  @type t :: %__MODULE__{
          card: String.t(),
          number: pos_integer() | nil,
          head: String.t() | nil,
          ci: String.t() | nil,
          merged: boolean(),
          files: [String.t()]
        }

  @enforce_keys [:card]
  defstruct [:card, :number, :head, :ci, merged: false, files: []]
end
