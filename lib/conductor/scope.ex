defmodule Conductor.Scope do
  @moduledoc """
  Who acts: the Account and its Role, for one request (a Phoenix 1.8 Scope; guides/architecture/security-and-policy.md,
  section 2). Every Command and Query takes a Scope as its first argument and asks the Authorizer with it; the Credo
  check `Conductor.Check.ScopeFirst` fails the build on a public function of a Command or Query that does not.

  The Authenticator builds the Scope of an Account with `for_account/2`. The CommandPicker acts with the system Scope
  of `system/0`, which has no Account.

  The Scope is its own top-level boundary. It calls nothing in Conductor, and every group may depend on it.
  """

  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [{Conductor, :compile}],
    exports: []

  @typedoc "The job an Account holds. `:system` is the Role of the system Scope alone."
  @type role :: :owner | :tech_lead | :engineer | :system

  @typedoc "The name of an Account, such as `\"dendral-tech-lead\"`; nil in the system Scope."
  @type account :: String.t() | nil

  @type t :: %__MODULE__{account: account(), role: role()}

  @enforce_keys [:role]
  defstruct [:account, :role]

  @account_roles [:owner, :tech_lead, :engineer]

  @doc "The Scope of `account` with `role`. The system Role has no Account, so only `system/0` builds it."
  @spec for_account(String.t(), :owner | :tech_lead | :engineer) :: t()
  def for_account(account, role) when is_binary(account) and role in @account_roles,
    do: %__MODULE__{account: account, role: role}

  @doc "The system Scope: the Role `:system` and no Account. The CommandPicker acts with it."
  @spec system() :: t()
  def system, do: %__MODULE__{account: nil, role: :system}
end
