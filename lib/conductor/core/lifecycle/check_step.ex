defmodule Conductor.Core.Lifecycle.CheckStep do
  @moduledoc """
  What each CheckStep module gives (guides/architecture/modules.md, section 5): one pure `check/1` of a Card's Facts,
  the fix Command that the CommandPicker picks when the check does not pass (nil when no Command can fix it), and the
  Facts that `check/1` reads.

  The Fingerprinter hashes the Facts that `facts/0` names, and the StateKeeper reuses a saved result while that
  fingerprint stays the same (conductor#71). So `check/1` reads no Fact that `facts/0` does not name;
  test/architecture/fingerprint_lists_test.exs fails, and names the module, when it does.
  """

  @callback facts() :: [atom(), ...]

  @callback check(Conductor.Core.Lifecycle.facts()) :: :pass | :fail
  @callback fix() :: atom() | nil
end
