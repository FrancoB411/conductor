defmodule Conductor.Core.Facts.Card do
  @moduledoc """
  A Fact the GitHost Sensor reads: the text of a Card (the body of its issue), the names of its labels, the time of
  the newest edit of its issue, and the state of its issue (`"open"` or `"closed"`; nil in a row saved before
  conductor#171), as the Git host gives it (guides/architecture/loop-and-state.md, section 3). The StateKeeper keeps the newest one as the Card's `:card` Fact,
  and the one of the Owner's move into Build as its `:approved` Fact (`Conductor.Core.Approval`).

  Conductor reads one label of a Card: the input label `change/irreversible`, by that full scoped name only
  (conductor#216). The org and conductor both name it so, and Gitea's `change` scope is exclusive, so the org label and
  the repo label read as one. The other labels of a Card are Conductor's own output, such as `Now: <state>`.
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

  # The Irreversible label: the label of a Card whose change cannot be undone.
  @irreversible "change/irreversible"

  @doc "True when `labels`, the names of a Card's labels, hold the Irreversible label."
  @spec irreversible?([String.t()]) :: boolean()
  def irreversible?(labels), do: @irreversible in labels
end
