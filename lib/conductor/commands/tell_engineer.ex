defmodule Conductor.Commands.TellEngineer do
  @moduledoc """
  Tells the Engineer of a Card that CI ended red on a commit of its pull request (conductor#66;
  guides/architecture/card-lifecycle.md, "Red CI"). It is the fix Command of the Check CIGreen. The CommandPicker
  picks it once for each red commit, and only for the first: a second red commit gets the Fresh Start instead. The
  AI Session Adapter types the prompt into the Engineer's session and keeps the session, so a busy Engineer reads it
  after its turn.

  It names the red commit by its fingerprint, and each failed check of the commit with the address of its log, which
  it reads from the GitHost (conductor#274). A request to run CIGreen again adds `:again-<time>` to the fingerprint,
  and names the time in the job (`again`, conductor#204), so TellEngineer takes that suffix off.

  It asks the Authorizer first; only the system Scope and the Owner may tell an Engineer. With no Engineer running on
  the Card, it fails, and ObanUniqueJob tries it again, as the Fresh Start does.
  """

  use Conductor.Command,
    name: :tell_engineer,
    moves_card: true,
    params: [card: "card", commit: "fingerprint"],
    optional: [again: "again"]

  alias Conductor.Adapters.AISession
  alias Conductor.Adapters.GitHost
  alias Conductor.Authorizer
  alias Conductor.Core.Facts.RunAgain
  alias Conductor.Scope

  @doc "Tells the Engineer of `card` that CI ended red on `commit`, when `scope` may do it."
  @spec run(Scope.t(), %{
          required(:card) => String.t(),
          required(:commit) => String.t(),
          optional(:again) => String.t()
        }) :: :ok | {:error, term()}
  def run(%Scope{} = scope, %{card: card, commit: commit} = params) do
    commit =
      if params[:again],
        do: RunAgain.plain(commit, params.again),
        else: commit

    with :ok <- Authorizer.authorize(scope, :tell_engineer, card),
         true <- AISession.running?(card) || {:error, :not_running},
         {:ok, checks} <- GitHost.failed_checks(card, commit),
         do: AISession.tell_red_ci(card, commit, checks)
  end
end
