defmodule Conductor.Commands.NotifyEngineer do
  @moduledoc """
  Tells the Engineer of a Card in Build of one new Input (conductor#57;
  docs/decisions/20261205222218-inputs-reach-the-engineer.md): a change of the Card text, or a new Comment of the
  Owner or the TechLead on the Card or its pull request. The CommandPicker picks it once for each Input, with the kind
  of the Input and its detail that `Conductor.Core.Notices` gives. The Engineer Adapter fills the prompt of that kind
  (`priv/prompts/engineer/<kind>.md`) and types it into the Engineer's session.

  It never types during a turn. While the Engineer works on a turn, or waits on a dialog, the Command waits
  30 seconds and asks again (Oban's snooze), so the notice reaches the Engineer between its turns. With no Engineer
  running on the Card, it types nothing: the next start reads the newest Card by itself.

  It asks the Authorizer first; only the system Scope and the Owner may notify an Engineer.

  **Bound:** one job for each Input of a Card in Build. A waiting job asks once each 30 seconds, until its Engineer
  ends a turn or ends; ObanUniqueJob keeps one job for each Input, and its removers delete it with its Card.
  """

  use Conductor.Command,
    name: :notify_engineer,
    params: [card: "card", input: "input", text: "text"]

  alias Conductor.Adapters.Engineer
  alias Conductor.Authorizer
  alias Conductor.Scope

  # The seconds between two asks while the Engineer works on a turn.
  @wait 30

  @doc """
  Types the notice of the Input `input` with its detail `text` into the session of the Engineer of `card`, when
  `scope` may do it: at once when the Engineer is between turns, `{:snooze, seconds}` while it works on a turn, and
  nothing when no Engineer runs.
  """
  @spec run(Scope.t(), %{card: String.t(), input: String.t(), text: String.t()}) ::
          :ok | {:snooze, pos_integer()} | {:error, term()}
  def run(%Scope{} = scope, %{card: card, input: input, text: text}) do
    with :ok <- Authorizer.authorize(scope, :notify_engineer, card) do
      cond do
        not Engineer.running?(card) -> :ok
        Engineer.between_turns?(card) -> Engineer.tell_input(card, input, text)
        true -> {:snooze, @wait}
      end
    end
  end
end
