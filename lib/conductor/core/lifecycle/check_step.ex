defmodule Conductor.Core.Lifecycle.CheckStep do
  @moduledoc """
  What each CheckStep module gives (guides/architecture/modules.md, section 5): one pure `check/1` of a Card's Facts,
  and the fix Command that the CommandPicker picks when the check does not pass (nil when no Command can fix it).
  """

  @callback check(Conductor.Core.Lifecycle.facts()) :: :pass | :fail
  @callback fix() :: atom() | nil
end
