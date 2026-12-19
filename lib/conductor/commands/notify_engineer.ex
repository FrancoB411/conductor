defmodule Conductor.Commands.NotifyEngineer do
  @moduledoc """
  Tells the Engineer of a Card in Build of one new Input (conductor#57;
  docs/decisions/20261205222218-inputs-reach-the-engineer.md): a change of the Card text, or a new Comment of the
  Owner or the TechLead on the Card or its pull request. The CommandPicker picks it once for each Input, with the kind
  of the Input and its detail that `Conductor.Core.Notices` gives. The AI Session Adapter fills the prompt of that kind
  (`priv/prompts/engineer/<kind>.md`) and types it into the Engineer's session.

  The CommandPicker also picks it when the Epic test of a Card of an Epic does not hold the Epic's newest Feature
  (`input: "epic_test"`, the fix of `EpicTestMatchesFeature`, conductor#201). Then the job names the Epic of the
  Card's milestone from the Facts (`epic`, `CommandPicker.with_card_text/2`, conductor#425, conductor#526), so the
  Command reads no Card and no milestone from the GitHost, and the AI Session Adapter types the prompt
  `priv/prompts/engineer/epic_test.md`, which names the Epic and the two files of its Epic test. That notice names the
  hash of the Scenarios of the Feature and of the Epic test (`scenarios`), so ObanUniqueJob tells the Engineer once for
  each (conductor#574).

  It never types during a turn. While the Engineer works on a turn, or waits on a dialog, the Command waits
  30 seconds and asks again (Oban's snooze), so the notice reaches the Engineer between its turns. With no Engineer
  running on the Card, it types nothing: the next start reads the newest Card by itself.

  It asks the Authorizer first; only the system Scope and the Owner may notify an Engineer.

  **Bound:** one job for each Input of a Card in Build. A waiting job asks once each 30 seconds, until its Engineer
  ends a turn or ends; ObanUniqueJob keeps one job for each Input, and its removers delete it with its Card.
  """

  use Conductor.Command,
    name: :notify_engineer,
    moves_card: true,
    params: [card: "card", input: "input", text: "text"],
    optional: [epic: "epic", scenarios: "scenarios"],
    input: [:scenarios]

  alias Conductor.Adapters.AISession
  alias Conductor.Authorizer
  alias Conductor.Core.Epic
  alias Conductor.Scope
  alias Conductor.Turns

  # The seconds between two asks while the Engineer works on a turn.
  @wait 30

  @doc """
  Types the notice of the Input `input` with its detail `text` into the session of the Engineer of `card`, when
  `scope` may do it: at once when the Engineer is between turns, `{:snooze, seconds}` while it works on a turn, and
  nothing when no Engineer runs.
  """
  @spec run(Scope.t(), %{
          required(:card) => String.t(),
          required(:input) => String.t(),
          required(:text) => String.t(),
          optional(:epic) => String.t() | nil
        }) :: :ok | {:snooze, pos_integer()} | {:error, term()}
  def run(%Scope{} = scope, %{card: card} = params) do
    with :ok <- Authorizer.authorize(scope, :notify_engineer, card) do
      cond do
        not AISession.running?(card) -> :ok
        Turns.between?(card) -> tell(card, params)
        true -> {:snooze, @wait}
      end
    end
  end

  # A stale Epic test names the Epic of the job; a job that names no Epic, as one of an older form, types nothing.
  defp tell(card, %{input: "epic_test"} = params) do
    case params[:epic] do
      epic when is_binary(epic) ->
        AISession.tell_epic_test(card, epic, Epic.feature_path(epic), Epic.runner_path(epic))

      nil ->
        :ok
    end
  end

  defp tell(card, %{input: input, text: text}), do: AISession.tell_input(card, input, text)
end
