defmodule Conductor.Authorizer.Policy do
  @moduledoc """
  The one policy of Conductor: which Role may do which action (LetMe; guides/architecture/security-and-policy.md,
  section 2). LetMe denies each action that no `allow` of its rule allows. Only `Conductor.Authorizer` calls it.

  It starts with one rule: the Owner may do every action. `:noop` is the only action, so the Owner rule and the deny
  can be tested; Card 4 (the loop) adds the real actions with its Commands, removes `:noop`, and gives the system Scope
  the actions the CommandPicker runs.
  """

  use LetMe.Policy, check_module: Conductor.Authorizer.Policy.Checks

  object :conductor do
    # The Owner may do every action: each new action goes in this list, and gets its other rules in its own block.
    action [:noop] do
      allow role: :owner
    end
  end
end
