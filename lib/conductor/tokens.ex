defmodule Conductor.Tokens do
  @moduledoc """
  Signs and checks the Engineer token and the TechLead token (guides/architecture/security-and-policy.md, section 3;
  docs/decisions/0024-api-and-authenticator.md).

  Conductor signs each token with `Phoenix.Token`, from its root secret (`secret_key_base` of the Endpoint). The two
  kinds have their own salt, so a token checks only as its own kind. An Engineer token names one Card. No token ends
  on a clock: the Authenticator refuses an Engineer token when its Card is not in Build or Review, so the token ends
  with its Card.

  The ClaudeCode Adapter signs a new Engineer token at each start of the Engineer. The Authenticator checks each token.
  The Tokens are their own top-level boundary, so both may call them.
  """

  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [{Conductor, :compile}],
    exports: []

  @engineer "conductor engineer token"
  @tech_lead "conductor tech lead token"
  @tech_lead_account "dendral-tech-lead"

  @doc "A new Engineer token for `card` (`<repo>#<n>`)."
  @spec engineer(String.t()) :: String.t()
  def engineer(card), do: Phoenix.Token.sign(secret(), @engineer, card)

  @doc "A new TechLead token."
  @spec tech_lead() :: String.t()
  def tech_lead, do: Phoenix.Token.sign(secret(), @tech_lead, @tech_lead_account)

  @doc """
  What `token` proves: `{:engineer, card}`, `{:tech_lead, account}`, or `{:error, :invalid}` for a token that no key
  of Conductor signed.
  """
  @spec verify(String.t()) ::
          {:ok, {:engineer, String.t()} | {:tech_lead, String.t()}} | {:error, :invalid}
  def verify(token) do
    Enum.find_value([engineer: @engineer, tech_lead: @tech_lead], {:error, :invalid}, fn {kind,
                                                                                          salt} ->
      case Phoenix.Token.verify(secret(), salt, token, max_age: :infinity) do
        {:ok, data} -> {:ok, {kind, data}}
        {:error, _why} -> nil
      end
    end)
  end

  defp secret, do: Application.fetch_env!(:conductor, ConductorWeb.Endpoint)[:secret_key_base]
end
