defmodule Conductor.Commands.ReportDelay do
  @moduledoc """
  Alerts the Owner of a Delay (conductor#83): it adds the `Delay` label to the Card and writes one comment with the
  Cause of the Stop and its start. A filter on the `Delay` label of the Board is the Owner's to-do list. The
  CommandPicker picks it once for each Stop that passes its time budget, and ObanUniqueJob drops a repeat; ShowState
  removes the label when the Stop ends.

  It asks the Authorizer first; only the system Scope and the Owner may report a Delay.
  """

  # shortcut: [sc-e64da578] the Delay label and a comment alert the Owner; the upgrade path is conductor#182

  use Conductor.Command, name: :report_delay, params: [card: "card", text: "text"]

  alias Conductor.Adapters.GitHost
  alias Conductor.Authorizer
  alias Conductor.Scope

  @doc "Adds the `Delay` label to `card` and writes the comment `text`, when `scope` may report a Delay."
  @spec run(Scope.t(), %{card: String.t(), text: String.t()}) :: :ok | {:error, term()}
  def run(%Scope{} = scope, %{card: card, text: text}) do
    with :ok <- Authorizer.authorize(scope, :report_delay, card),
         :ok <- GitHost.add_label(card, "Delay"),
         do: GitHost.add_comment(card, text)
  end
end
