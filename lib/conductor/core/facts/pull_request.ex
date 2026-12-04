defmodule Conductor.Core.Facts.PullRequest do
  @moduledoc """
  A Fact the GitHost Sensor reads: the pull request of a Card, its newest commit (`head`), its CI result, whether it
  is merged, and the paths of the files it changes (`files`) (guides/architecture/loop-and-state.md, section 3).
  `number` is nil while the Card has no pull request. `unlinked` is the number of an open pull request on the Card's
  branch that the Git host does not link to the Card, so a merge would not close it (conductor#160); nil for none.
  """

  @type t :: %__MODULE__{
          card: String.t(),
          number: pos_integer() | nil,
          head: String.t() | nil,
          ci: String.t() | nil,
          merged: boolean(),
          files: [String.t()],
          unlinked: pos_integer() | nil
        }

  @enforce_keys [:card]
  defstruct [:card, :number, :head, :ci, :unlinked, merged: false, files: []]
end
