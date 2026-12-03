defmodule Conductor.Core.Events.InputChanged do
  @moduledoc """
  The Event the StateKeeper publishes when an input that the Owner approved with the move into Build changes: the
  Card's Story, its label, or a locked file that its pull request changes (`Conductor.Core.Approval`, conductor#84). It
  holds the key that names the change once, with the time of the Card's newest edit and the newest commit, and the text of the comment that
  tells the Owner.
  """

  @type t :: %__MODULE__{card: String.t(), key: String.t(), text: String.t()}

  @enforce_keys [:card, :key, :text]
  defstruct [:card, :key, :text]
end
