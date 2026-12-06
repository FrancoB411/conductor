defmodule Conductor.Commands.WriteSettings do
  @moduledoc """
  Writes the settings of the AI coding tool of one session again: the deny rules of the tool policy, but those that a
  live grant lifts (guides/architecture/tool-policy.md, section 4, "The Adapter closes the one gap"; conductor#72). The
  deny rules of the settings refuse a command even when the hook allows it, so the settings must drop the rule of a
  live grant, and take it back when the grant ends. For an Engineer, the settings also deny each locked file that the
  Card does not name (conductor#126).

  The API hands it at each start and end of a grant and at each start of a session, with the Account, the rules that
  its live grants lift and the locked files to deny. It asks the Authorizer first; only the system Scope and the Owner
  may write the settings.

  A job queued before conductor#126 holds no locked files: the settings of an Engineer then deny each locked file of
  its repo, and the next start of its session names the ones its Card names.
  """

  use Conductor.Command,
    name: :write_settings,
    params: [account: "card", lifted: "lifted"],
    optional: [locked: "locked"]

  alias Conductor.Adapters.AISession
  alias Conductor.Authorizer
  alias Conductor.Core.Approval
  alias Conductor.Scope

  @doc """
  Writes the settings of the session of `account`, with the deny rules `lifted` left out and the locked files `locked`
  denied, when `scope` may.
  """
  @spec run(Scope.t(), %{
          required(:account) => String.t(),
          required(:lifted) => [String.t()],
          optional(:locked) => [String.t()]
        }) :: :ok | {:error, term()}
  def run(%Scope{} = scope, %{account: account, lifted: lifted} = params) do
    with :ok <- Authorizer.authorize(scope, :write_settings, account),
         do:
           AISession.write_settings(
             account,
             lifted,
             Map.get_lazy(params, :locked, fn -> all_locked(account) end)
           )
  end

  defp all_locked(account) do
    case Scope.engineer_card(account) do
      nil -> []
      card -> Approval.unnamed_locked_files(card, nil)
    end
  end
end
