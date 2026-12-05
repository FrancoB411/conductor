defmodule Conductor.Core.Events.InputArrived do
  @moduledoc """
  The Event the StateKeeper publishes for each new Input of a Card in Build (conductor#57; `Conductor.Core.Notices`): a
  change of the Card text, or a new Comment of the Owner or the TechLead on the Card or its pull request. It holds the
  key that names the Input once, the kind of the Input (`card_changed`, `new_comment` or `new_pull_request_comment`),
  and its detail: the sections that changed, or the Comment's text on one line.

  `of/4` makes it.
  """

  alias Conductor.Core.Notices

  @type t :: %__MODULE__{card: String.t(), key: String.t(), input: String.t(), detail: String.t()}

  @enforce_keys [:card, :key, :input, :detail]
  defstruct [:card, :key, :input, :detail]

  @doc "The Events of `card` when its Facts go from `saved` to `facts` and its walk gives `walk`: one for each Input."
  @spec of(String.t(), map(), map(), %{stage: atom()}) :: [t()]
  def of(card, saved, facts, %{stage: stage}),
    do:
      for(
        notice <- Notices.of(card, saved, facts, stage),
        do: %__MODULE__{card: card, key: notice.key, input: notice.input, detail: notice.detail}
      )
end
