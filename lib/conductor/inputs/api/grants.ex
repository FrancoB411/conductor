defmodule Conductor.Inputs.API.Grants do
  @moduledoc """
  Records the Owner's grant line (guides/architecture/tool-policy.md, section 4; conductor#72). The line comes on one
  of two paths, and `via` names it:

  - `terminal`: the Owner sends it with the Command `grant` (`POST /api/commands/grant`, `{"line": ...}`).
  - `tech lead chat`: the Owner types it in the TechLead's chat, and the TechLead's UserPromptSubmit hook sends it
    (`Conductor.Inputs.API.HookRoute`). The grant is the Owner's: the line acts with the Owner's Scope.

  The Authorizer refuses the Command `grant` for every Role but the Owner, and reads the line into its fields. The
  StateKeeper records the grant with the Owner's line as written. It lasts `write_grant_max_min` minutes at most
  (`config :conductor, Conductor.Inputs.API`).

  Each start or end of a grant changes the deny rules that the settings of the Account's session hold, so it hands the
  Command `write_settings` (`Conductor.Inputs.API.SettingsJob`).
  """

  alias Conductor.Authorizer
  alias Conductor.Inputs.API.SettingsJob
  alias Conductor.Inputs.Sensors.Clock
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Scope

  @typedoc "What a grant line did."
  @type result ::
          {:granted, map()}
          | {:withdrawn, [map()]}
          | {:error, :unauthorized}
          | {:error, String.t()}

  @doc "Records the grant or the withdraw of `line` for the Owner's `scope`, sent by `via`; or why not."
  @spec record(Scope.t(), String.t(), String.t()) :: result()
  def record(%Scope{} = scope, line, via) do
    with :ok <- Authorizer.authorize(scope, :grant) do
      case Authorizer.read_grant(line) do
        {:grant, fields} -> grant(scope, fields, line, via)
        {:withdraw, account} -> withdraw(account)
        {:error, reason} -> {:error, reason}
      end
    end
  end

  @doc "The Owner's Scope, for a line of the Owner that the TechLead's chat relays."
  @spec owner() :: Scope.t()
  def owner do
    owner = Application.fetch_env!(:conductor, Conductor.Inputs.API.Authenticator)[:owner]
    Scope.for_account(owner, :owner)
  end

  defp grant(scope, fields, line, via) do
    at = Clock.now()

    {:ok, grant} =
      StateKeeper.grant(
        %{
          account: fields.account,
          rule: fields.rule,
          card: fields.card,
          count: fields.count,
          line: line,
          granted_by: scope.account,
          via: via,
          expires_at: at + max_minutes() * 60
        },
        at
      )

    SettingsJob.hand(grant.account, "grant-#{grant.id}-start")
    {:granted, grant}
  end

  defp withdraw(account) do
    ended = StateKeeper.withdraw(account, Clock.now())
    Enum.each(ended, &SettingsJob.hand(account, "grant-#{&1.id}-end"))
    {:withdrawn, ended}
  end

  defp max_minutes,
    do: Application.fetch_env!(:conductor, Conductor.Inputs.API)[:write_grant_max_min]
end
