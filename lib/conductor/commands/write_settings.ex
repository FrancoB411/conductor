defmodule Conductor.Commands.WriteSettings do
  @moduledoc """
  Writes the settings of the AI coding tool of one session again: the deny rules of the tool policy, but those that a
  live grant lifts (guides/architecture/tool-policy.md, section 4, "The Adapter closes the one gap"; conductor#72). The
  deny rules of the settings refuse a command even when the hook allows it, so the settings must drop the rule of a
  live grant, and take it back when the grant ends. For an Engineer, the settings also deny each locked file that the
  Card does not name (conductor#126).

  The API hands it at each start and end of a grant and at each start of a session, with the Account, the rules that
  its live grants lift, the locked files to deny and, for an Engineer, its Card as the Board names it (conductor#327):
  the Command reads no Card from the Account, as only the API holds the Board's Cards. It asks the Authorizer first;
  only the system Scope and the Owner may write the settings.

  A job queued before conductor#327 holds no Card: for an Engineer it writes nothing, and the next start of the
  Engineer's session hands the write again with its Card. For the TechLead it denies no locked file, as before.
  """

  use Conductor.Command,
    name: :write_settings,
    params: [account: "card", lifted: "lifted"],
    optional: [locked: "locked", engineer: "engineer"]

  alias Conductor.Adapters.AISession
  alias Conductor.Authorizer
  alias Conductor.Scope

  @doc """
  Writes the settings of the session of `account`, with the deny rules `lifted` left out and the locked files `locked`
  denied, when `scope` may. `engineer` is the Card of an Engineer's `account` as the Board names it, which the API
  reads with the Board's Cards (conductor#327); nil for the TechLead. A job with no `engineer` and an Engineer's
  `account` writes nothing, as it cannot name the Card.
  """
  @spec run(Scope.t(), %{
          required(:account) => String.t(),
          required(:lifted) => [String.t()],
          optional(:locked) => [String.t()],
          optional(:engineer) => String.t() | nil
        }) :: :ok | {:error, term()}
  def run(%Scope{} = scope, %{account: account, lifted: lifted} = params) do
    with :ok <- Authorizer.authorize(scope, :write_settings, account),
         {:ok, session} <- session(account, params),
         do: AISession.write_settings(session, lifted, Map.get(params, :locked, []))
  end

  defp session(account, params) do
    cond do
      account == Scope.tech_lead_account() -> {:ok, :tech_lead}
      card = params[:engineer] -> {:ok, card}
      true -> :ok
    end
  end
end
