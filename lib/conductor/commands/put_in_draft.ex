defmodule Conductor.Commands.PutInDraft do
  @moduledoc """
  Puts a Card that is on no Board column into Draft (conductor#311). A Card that the TechLead files is on no board, so
  the Owner cannot see it: the TechLead sends this Command through the API, and Conductor adds the Card with its own
  Git host token, so the TechLead needs no board token of its own.

  It reuses the add of `Conductor.Commands.Board.Draft`: the GitHost adds the Card to Draft, adds nothing for a Card in
  Draft already, refuses a Card in another column, and never takes a Card of another project. A refused Card stops
  the job with its reason, as a second try gives the same answer: the Owner moves a Card on the Board.

  Before the add, it reads the text of the Card and refuses a Card that breaks a rule of `Conductor.Core.CardSpec`
  (conductor#433). So `SpecValid` does not stop the Card for that text after the Owner starts it. ObanUniqueJob writes
  each broken rule into the Action log. The TechLead fixes the text and sends the Command again. The Command reads the
  text from the GitHost, as Conductor can have no Fact, or an old one, of a Card on no board.

  It asks the Authorizer first; only the system Scope, the Owner and the TechLead may put a Card in Draft.
  """

  use Conductor.Command,
    name: :put_in_draft,
    moves_card: true,
    tool: [
      args: [card: "the Card, as <repo>#<n>"]
    ]

  alias Conductor.Adapters.GitHost
  alias Conductor.Authorizer
  alias Conductor.Core.CardSpec
  alias Conductor.Scope

  @doc """
  Adds `card` to the Draft column when it is on no column and its text breaks no rule of the Card spec, when `scope`
  may do it.
  """
  @spec run(Scope.t(), %{card: String.t()}) :: :ok | {:cancel, term()} | {:error, term()}
  def run(%Scope{} = scope, %{card: card}) do
    with :ok <- Authorizer.authorize(scope, :put_in_draft, card),
         {:ok, %{body: body}} <- GitHost.card(card),
         :ok <- follows_spec(body) do
      case GitHost.add(card, "Draft") do
        :ok -> :ok
        {:error, {:on_board, _column} = reason} -> {:cancel, reason}
        {:error, {:other_project, _project} = reason} -> {:cancel, reason}
        error -> error
      end
    end
  end

  # A second try reads the same text, so a broken rule stops the job.
  defp follows_spec(body) do
    case CardSpec.problems(body) do
      [] -> :ok
      problems -> {:cancel, "Card spec: " <> Enum.join(problems, "; ")}
    end
  end
end
