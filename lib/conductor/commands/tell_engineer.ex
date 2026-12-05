defmodule Conductor.Commands.TellEngineer do
  @moduledoc """
  Tells the Engineer of a Card that CI ended red on a commit of its pull request (conductor#66;
  guides/architecture/card-lifecycle.md, "Red CI"). It is the fix Command of the Check CIGreen. The CommandPicker
  picks it once for each red commit, and only for the first: a second red commit gets the Fresh Start instead. The
  Engineer Adapter types the prompt into the Engineer's session and keeps the session, so a busy Engineer reads it
  after its turn.

  It names the red commit by its `commit` arg. A job kept before conductor#204 names it by its fingerprint only; a
  request to run CIGreen again adds the time of the request to the fingerprint, so the fingerprint is the commit no
  more.

  It asks the Authorizer first; only the system Scope and the Owner may tell an Engineer. With no Engineer running on
  the Card, it fails, and ObanUniqueJob tries it again, as the Fresh Start does.
  """

  use Conductor.Command,
    name: :tell_engineer,
    params: [card: "card", fingerprint: "fingerprint"],
    optional: [commit: "commit"]

  alias Conductor.Adapters.Engineer
  alias Conductor.Authorizer
  alias Conductor.Scope

  @doc "Tells the Engineer of `card` that CI ended red on `commit`, when `scope` may do it."
  @spec run(Scope.t(), %{
          required(:card) => String.t(),
          required(:fingerprint) => String.t(),
          optional(:commit) => String.t()
        }) :: :ok | {:error, term()}
  def run(%Scope{} = scope, %{card: card} = params) do
    commit = params[:commit] || params.fingerprint

    with :ok <- Authorizer.authorize(scope, :tell_engineer, card) do
      if Engineer.running?(card), do: Engineer.tell(card, commit), else: {:error, :not_running}
    end
  end
end
