defmodule Conductor.Core.Facts.Shortcuts do
  @moduledoc """
  A Fact the GitHost Sensor reads (conductor#198; guides/architecture/validation-and-review.md, section 6): the shortcut
  tags that the Card's text lists on its `Fixes shortcuts:` lines, and the newest search for them, from the marker of
  its comment. Each tag is `<repo>/<id>`, such as `conductor/sc-0f9566ea`, sorted. The search names the commit it read,
  the tags it searched for, and the tags that stay in the code. The StateKeeper keeps it as the Card's `:shortcuts`
  Fact.
  """

  @typedoc "One search: the commit it read, the tags it searched for, and the tags that stay."
  @type search :: %{commit: String.t(), listed: [String.t()], stays: [String.t()]}

  @type t :: %__MODULE__{card: String.t(), listed: [String.t()], search: search() | nil}

  @enforce_keys [:card]
  defstruct [:card, :search, listed: []]
end
