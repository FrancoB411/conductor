defmodule Conductor.Scope do
  @moduledoc """
  Who acts: the Account and its Role, for one request (a Phoenix 1.8 Scope; guides/architecture/security-and-policy.md,
  section 2). Every Command and Query takes a Scope as its first argument and asks the Authorizer with it; the Credo
  check `Conductor.Check.ScopeFirst` fails the build on a public function of a Command or Query that does not.

  The Authenticator builds the Scope of an Account (`for_account/2`, `for_engineer/1`); an Engineer's Scope holds its
  Card too. The CommandPicker acts with the system Scope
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

  @typedoc "The Card of an Engineer's Scope, as `<repo>#<n>`; nil in every other Scope."
  @type card :: String.t() | nil

  @type t :: %__MODULE__{account: account(), role: role(), card: card()}

  # The one Account of the TechLead: its token names it, and its grants are Facts of it.
  @tech_lead_account "dendral-tech-lead"

  @enforce_keys [:role]
  defstruct [:account, :role, :card]

  @doc """
  The Scope of `account` with `role`: the Owner or the TechLead. The Authenticator builds it after it proves the
  Account (docs/decisions/0029-api-and-authenticator.md).
  """
  @spec for_account(String.t(), :owner | :tech_lead) :: t()
  def for_account(account, role) when role in [:owner, :tech_lead],
    do: %__MODULE__{account: account, role: role}

  @doc """
  The Scope of the Engineer of `card` (`<repo>#<n>`): one Account for each Engineer's session, `card-<repo>-<n>`, the
  name of its session. The Authorizer compares its Card with the Card of the object.
  """
  @spec for_engineer(String.t()) :: t()
  def for_engineer(card),
    do: %__MODULE__{
      account: "card-" <> String.replace(card, "#", "-"),
      role: :engineer,
      card: card
    }

  @doc """
  The Card of the Engineer Account `account` (`card-<repo>-<n>` gives `<repo>#<n>`), or nil for an Account of no
  Engineer. The number follows the last `-`, as a repo name may hold a `-`.
  """
  @spec engineer_card(String.t()) :: card()
  def engineer_card("card-" <> name) do
    case Regex.run(~r/\A(.+)-(\d+)\z/, name) do
      [_name, repo, number] -> "#{repo}##{number}"
      nil -> nil
    end
  end

  def engineer_card(_account), do: nil

  @doc "The Account of the TechLead."
  @spec tech_lead_account() :: String.t()
  def tech_lead_account, do: @tech_lead_account

  @doc "The system Scope: the Role `:system` and no Account. The CommandPicker acts with it."
  @spec system() :: t()
  def system, do: %__MODULE__{account: nil, role: :system}
end
