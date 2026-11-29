defmodule Conductor.Core.CommandPicker do
  @moduledoc """
  Picks the next Commands from each Event (guides/architecture/modules.md, section 5). The Event is its only input, and
  the Commands are its only output; the EventBus hands them to ObanUniqueJob, which drops a repeat.
  """

  alias Conductor.Core.Events.CardChanged

  @typedoc "A picked Command: its name, its Card and the fingerprint by which ObanUniqueJob drops a repeat."
  @type command :: %{command: atom(), card: String.t(), fingerprint: String.t()}

  @doc "The Commands for `event`: the fix Command that the Event names, when it has a fingerprint."
  @spec pick(CardChanged.t()) :: [command()]
  def pick(%CardChanged{fix: :merge_pull_request, fingerprint: head} = event)
      when is_binary(head),
      do: [%{command: :merge_pull_request, card: event.card, fingerprint: head}]

  def pick(%CardChanged{}), do: []
end
