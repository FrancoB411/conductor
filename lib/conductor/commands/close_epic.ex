defmodule Conductor.Commands.CloseEpic do
  @moduledoc """
  Closes an Epic when the merge of a Card of the Epic meets it (conductor#201; guides/architecture/card-lifecycle.md,
  "Epic done"). The CommandPicker picks it from the `EpicMet` Event once for each merge, and ObanUniqueJob drops a
  repeat.

  It writes one comment on the Epic that names the Card and the merged commit (`Conductor.Core.Epic.closed_text/3`),
  then closes the Epic. It does nothing to an Epic that is closed already, such as one that a person closed, or one
  that the merge of another Card of the Epic closed. It writes no second comment: when a close failed after the comment,
  Oban runs the Command again, and the Command finds its comment by its marker and only closes the Epic.

  It asks the Authorizer first; only the system Scope and the Owner may close an Epic.
  """

  use Conductor.Command, name: :close_epic, params: [card: "card", epic: "epic", head: "head"]

  alias Conductor.Adapters.GitHost
  alias Conductor.Authorizer
  alias Conductor.Core.Epic
  alias Conductor.Scope

  @doc "Closes the open `epic` with one comment that names `card` and its merged commit `head`, when `scope` may do it."
  @spec run(Scope.t(), %{card: String.t(), epic: String.t(), head: String.t()}) ::
          :ok | {:error, term()}
  def run(%Scope{} = scope, %{card: card, epic: epic, head: head}) do
    with :ok <- Authorizer.authorize(scope, :close_epic, card),
         {:ok, %{state: "open"}} <- GitHost.card(epic),
         {:ok, comments} <- GitHost.comments(epic),
         :ok <- comment_once(epic, comments, Epic.closed_text(epic, card, head)) do
      GitHost.close(epic)
    else
      {:ok, %{state: _closed}} -> :ok
      error -> error
    end
  end

  defp comment_once(epic, comments, text),
    do: if(Epic.closed?(comments), do: :ok, else: GitHost.add_comment(epic, text))
end
