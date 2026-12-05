defmodule Conductor.Commands.WriteSettings do
  @moduledoc """
  Writes the settings of the AI coding tool of one session again: the deny rules of the tool policy, but those that a
  live grant lifts (guides/architecture/tool-policy.md, section 4, "The Adapter closes the one gap"; conductor#72). The
  deny rules of the settings refuse a command even when the hook allows it, so the settings must drop the rule of a
  live grant, and take it back when the grant ends.

  The API hands it at each start and end of a grant, with the Account and the rules that its live grants lift. It asks
  the Authorizer first; only the system Scope and the Owner may write the settings.
  """

  use Conductor.Command, name: :write_settings, params: [account: "card", lifted: "lifted"]

  alias Conductor.Adapters.Engineer
  alias Conductor.Authorizer
  alias Conductor.Scope

  @doc "Writes the settings of the session of `account`, with the deny rules `lifted` left out, when `scope` may."
  @spec run(Scope.t(), %{account: String.t(), lifted: [String.t()]}) :: :ok | {:error, term()}
  def run(%Scope{} = scope, %{account: account, lifted: lifted}) do
    with :ok <- Authorizer.authorize(scope, :write_settings, account),
         do: Engineer.write_settings(account, lifted)
  end
end
