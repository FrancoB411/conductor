defmodule Conductor.Scope do
  @moduledoc """
  Who acts: the Account and its Role, for one request (a Phoenix 1.8 Scope; guides/architecture/security-and-policy.md,
  section 2). Every Command and Query takes a Scope as its first argument and asks the Authorizer with it; the Credo
  check `Conductor.Check.ScopeFirst` fails the build on a public function of a Command or Query that does not.

  The Authenticator builds the Scope of an Account (`for_account/2`, `for_engineer/1`); an Engineer's Scope holds its
  Card too. The name of an Engineer, and its Card, come from `engineer_name/1` and `card_of/2` alone. The
  CommandPicker acts with the system Scope of `system/0`, which has no Account.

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
  The Scope of the Engineer of `card` (`<repo>#<n>`): one Account for each Engineer's session, `engineer_name/1`, the
  name of its session. The Authorizer compares its Card with the Card of the object.
  """
  @spec for_engineer(String.t()) :: t()
  def for_engineer(card),
    do: %__MODULE__{account: engineer_name(card), role: :engineer, card: card}

  @doc """
  The name of the Engineer of `card` (`<repo>#<n>`): `card-<repo>-<n>` in lowercase (conductor#327). It names the
  Engineer's Linux user, its Account and its session, and a Linux user name has no capitals, so the root helper
  (priv/adapters/shell/session-user-root.sh) refuses any other. `card_of/2` reads the Card back. No other code builds
  the name.
  """
  @spec engineer_name(String.t()) :: String.t()
  def engineer_name(card), do: "card-" <> String.downcase(String.replace(card, "#", "-"))

  @doc """
  The Card of the Engineer name `name` (`card-<repo>-<n>`, `engineer_name/1`), or nil for a name of no Engineer. The
  name is lowercase, so the Card of `cards` (the Board's Cards) whose name it is comes back with the capitals of its
  repo, such as `Dendral-Platform#716`. With no such Card, the Card is `<repo>#<n>` as the name writes it. The number
  follows the last `-`, as a repo name may hold a `-`. No other code parses the name.

  So each caller whose Card reaches a Fact, a Command or a Scope passes the Board's Cards (`StateKeeper.cards/0`): the
  Authenticator, the Engineers Sensor and the API's settings job. A Command or an Adapter reads no Card from a name: it
  gets the Card from its caller. With `[]`, the Card serves only to build the same name again.
  """
  @spec card_of(String.t(), [String.t()]) :: card()
  def card_of(name, cards)

  def card_of("card-" <> rest = name, cards) do
    case Regex.run(~r/\A(.+)-(\d+)\z/, rest) do
      [_rest, repo, number] ->
        Enum.find(cards, "#{repo}##{number}", &(engineer_name(&1) == String.downcase(name)))

      nil ->
        nil
    end
  end

  def card_of(_name, _cards), do: nil

  @doc "The Account of the TechLead."
  @spec tech_lead_account() :: String.t()
  def tech_lead_account, do: @tech_lead_account

  @doc "The system Scope: the Role `:system` and no Account. The CommandPicker acts with it."
  @spec system() :: t()
  def system, do: %__MODULE__{account: nil, role: :system}
end
